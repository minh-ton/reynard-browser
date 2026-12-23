//
//  LockdownTunnel.m
//  Reynard
//
//  Created by Minh Ton on 23/12/26.
//

#import "LockdownTunnel.h"
#import "IdeviceFFI.h"
#import "JITErrors.h"
#import "JITUtils.h"

#include <arpa/inet.h>
#include <errno.h>
#include <net/if.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

static const uint16_t lockdowndPort = 62078;

static IdeviceHandle *connectToLocalPort(uint16_t port, NSError **error) {
    unsigned int loopbackIndex = if_nametoindex("lo0");
    struct sockaddr_in6 address = {0};
    address.sin6_len = sizeof(address);
    address.sin6_family = AF_INET6;
    address.sin6_port = htons(port);
    address.sin6_scope_id = loopbackIndex;
    
    inet_pton(AF_INET6, "fe80:ff00::1", &address.sin6_addr);
    
    int enabled = 1;
    int socketDescriptor = socket(AF_INET6, SOCK_STREAM, 0);
    BOOL connected = socketDescriptor >= 0
    && setsockopt(socketDescriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, sizeof(enabled)) == 0
    && setsockopt(socketDescriptor, IPPROTO_IPV6, IPV6_BOUND_IF, &loopbackIndex, sizeof(loopbackIndex)) == 0
    && connect(socketDescriptor, (const struct sockaddr *)&address, sizeof(address)) == 0;
    
    if (!connected) {
        logger([NSString stringWithFormat:@"Failed to connect to local port %u: %s", port, strerror(errno)]);
        if (socketDescriptor >= 0) close(socketDescriptor);
        if (error) *error = MakeError(LocalPortConnectFailed);
        return NULL;
    }
    
    IdeviceHandle *device = NULL;
    IdeviceFfiError *ffiError = idevice_from_fd(socketDescriptor, "Reynard", &device);
    close(socketDescriptor);
    if (ffiError) {
        if (error) *error = MakeFFIError(LocalPortConnectFailed, ffiError);
        idevice_error_free(ffiError);
        return NULL;
    }
    
    return device;
}

static IdeviceHandle *connectLockdownService(const char *serviceName, IdevicePairingFile *pairingFile, NSError **error) {
    IdeviceHandle *device = connectToLocalPort(lockdowndPort, error);
    if (!device) return NULL;
    
    uint16_t port = 0;
    bool ssl = false;
    LockdowndClientHandle *lockdownClient = NULL;
    IdeviceFfiError *ffiError = lockdownd_new(device, &lockdownClient);
    if (!ffiError) ffiError = lockdownd_start_session(lockdownClient, pairingFile);
    if (!ffiError) ffiError = lockdownd_start_service(lockdownClient, serviceName, &port, &ssl);
    if (lockdownClient) lockdownd_client_free(lockdownClient);
    
    if (ffiError) {
        if (error) *error = MakeFFIError(LockdownServiceStartFailed, ffiError);
        idevice_error_free(ffiError);
        return NULL;
    }
    
    IdeviceHandle *service = connectToLocalPort(port, error);
    if (!service) return NULL;
    
    ffiError = ssl ? idevice_start_session(service, pairingFile, false) : NULL;
    if (ffiError) {
        if (error) *error = MakeFFIError(LockdownServiceStartFailed, ffiError);
        idevice_error_free(ffiError);
        idevice_free(service);
        return NULL;
    }
    
    return service;
}

static HeartbeatClientHandle *connectHeartbeat(IdevicePairingFile *pairingFile, NSError **error) {
    IdeviceHandle *service = connectLockdownService("com.apple.mobile.heartbeat", pairingFile, error);
    if (!service) return NULL;
    
    uint64_t nextInterval = 0;
    HeartbeatClientHandle *heartbeatClient = NULL;
    IdeviceFfiError *ffiError = heartbeat_new(service, &heartbeatClient);
    if (!ffiError) ffiError = heartbeat_get_marco(heartbeatClient, 5, &nextInterval);
    if (!ffiError) ffiError = heartbeat_send_polo(heartbeatClient);
    
    if (ffiError) {
        if (error) *error = MakeFFIError(HeartbeatConnectFailed, ffiError);
        idevice_error_free(ffiError);
        if (heartbeatClient) heartbeat_client_free(heartbeatClient);
        return NULL;
    }
    
    return heartbeatClient;
}

static BOOL connectTunnel(IdevicePairingFile *pairingFile, AdapterHandle **adapter, RsdHandshakeHandle **handshake, NSError **error) {
    IdeviceHandle *service = connectLockdownService("com.apple.internal.devicecompute.CoreDeviceProxy", pairingFile, error);
    if (!service) return NO;
    
    uint16_t rsdPort = 0;
    CoreDeviceProxyHandle *proxy = NULL;
    ReadWriteOpaque *rsdStream = NULL;
    
    IdeviceFfiError *ffiError = core_device_proxy_new(service, &proxy);
    if (!ffiError) ffiError = core_device_proxy_get_server_rsd_port(proxy, &rsdPort);
    if (!ffiError) ffiError = core_device_proxy_create_tcp_adapter(proxy, adapter);
    if (!ffiError) ffiError = adapter_connect(*adapter, rsdPort, &rsdStream);
    if (!ffiError) ffiError = rsd_handshake_new(rsdStream, handshake);
    
    if (ffiError) {
        if (error) *error = MakeFFIError(LockdownTunnelCreateFailed, ffiError);
        idevice_error_free(ffiError);
        if (*adapter) adapter_free(*adapter);
        return NO;
    }
    
    return YES;
}

DeviceProvider *createLockdownDeviceProvider(NSString *pairingFilePath, NSError **error) {
    if (![[NSFileManager defaultManager] fileExistsAtPath:pairingFilePath]) {
        if (error) *error = MakeError(PairingFileMissing);
        return NULL;
    }
    
    IdevicePairingFile *pairingFile = NULL;
    IdeviceFfiError *ffiError = idevice_pairing_file_read(pairingFilePath.fileSystemRepresentation, &pairingFile);
    if (ffiError) {
        if (error) *error = MakeFFIError(PairingFileReadFailed, ffiError);
        idevice_error_free(ffiError);
        return NULL;
    }
    
    AdapterHandle *adapter = NULL;
    RsdHandshakeHandle *handshake = NULL;
    
    HeartbeatClientHandle *heartbeatClient = connectHeartbeat(pairingFile, error);
    BOOL connected = heartbeatClient && connectTunnel(pairingFile, &adapter, &handshake, error);
    idevice_pairing_file_free(pairingFile);
    
    if (!connected) {
        if (heartbeatClient) heartbeat_client_free(heartbeatClient);
        return NULL;
    }
    
    return createDeviceProviderForTunnel(adapter, handshake, heartbeatClient, error);
}
