//
//  JITSupport.m
//  Reynard
//
//  Created by Minh Ton on 11/3/2026.
//

#import "JITSupport.h"
#import "JITErrors.h"
#import "JITUtils.h"
#import "IdeviceFFI.h"

#include <arpa/inet.h>
#include <errno.h>
#include <net/if.h>
#include <netinet/in.h>
#include <stdatomic.h>
#include <sys/socket.h>
#include <unistd.h>

static const uint16_t lockdowndPort = 62078;
static const uint16_t rppairingPort = 49152;

struct DeviceProvider {
    AdapterHandle *adapter;
    RsdHandshakeHandle *handshake;
    HeartbeatClientHandle *heartbeatClient;
    atomic_int referenceCount;
};

dispatch_queue_t debugServiceQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken,^{
        queue = dispatch_queue_create("com.minh-ton.Reynard.JITSupport.DebugServiceQueue", DISPATCH_QUEUE_CONCURRENT);
    });
    return queue;
}

dispatch_queue_t debugSessionStateQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.minh-ton.Reynard.JITSupport.DebugSessionStateQueue", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

NSMutableSet<NSNumber *> *activeDebugSessionPIDs(void) {
    static NSMutableSet<NSNumber *> *activePIDs;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        activePIDs = [NSMutableSet set];
    });
    return activePIDs;
}

NSMutableSet<NSNumber *> *detachRequestedDebugSessionPIDs(void) {
    static NSMutableSet<NSNumber *> *requestedPIDs;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        requestedPIDs = [NSMutableSet set];
    });
    return requestedPIDs;
}

static void registerDebugSessionPID(int32_t pid) {
    if (pid <= 0) return;
    
    dispatch_sync(debugSessionStateQueue(), ^{
        NSNumber *key = @(pid);
        [activeDebugSessionPIDs() addObject:key];
        [detachRequestedDebugSessionPIDs() removeObject:key];
    });
}

static void unregisterDebugSessionPID(int32_t pid) {
    if (pid <= 0) return;
    
    dispatch_sync(debugSessionStateQueue(), ^{
        NSNumber *key = @(pid);
        [activeDebugSessionPIDs() removeObject:key];
        [detachRequestedDebugSessionPIDs() removeObject:key];
    });
}

static BOOL shouldDetachDebugSessionPID(int32_t pid) {
    if (pid <= 0) return NO;
    
    __block BOOL shouldDetach = NO;
    dispatch_sync(debugSessionStateQueue(), ^{
        shouldDetach = [detachRequestedDebugSessionPIDs() containsObject:@(pid)];
    });
    return shouldDetach;
}

static void startHeartbeat(DeviceProvider *provider) {
    dispatch_queue_t heartbeatQueue = dispatch_queue_create("com.minh-ton.Reynard.JITSupport.ProviderHeartbeatQueue",DISPATCH_QUEUE_SERIAL);
    retainDeviceProvider(provider);
    
    dispatch_async(heartbeatQueue, ^{
        uint64_t currentInterval = 15;
        while (atomic_load(&provider->referenceCount) > 1) {
            uint64_t newInterval = 0;
            IdeviceFfiError *ffiError = heartbeat_get_marco(provider->heartbeatClient, currentInterval, &newInterval);
            
            if (ffiError) {
                idevice_error_free(ffiError);
                break;
            }
            
            currentInterval = newInterval + 5;
            ffiError = heartbeat_send_polo(provider->heartbeatClient);
            if (ffiError) {
                idevice_error_free(ffiError);
                break;
            }
        }
        
        releaseDeviceProvider(provider);
    });
}

// MARK: JIT enablement on 17.4+

BOOL sendDebugCommand(DebugProxyHandle *debugProxy, NSString *commandString, NSString **responseOut, NSError **error) {
    DebugserverCommandHandle *command = debugserver_command_new(commandString.UTF8String, NULL, 0);
    if (!command) {
        if (error) *error = MakeError(DebugCommandCreateFailed);
        return NO;
    }
    
    char *response = NULL;
    IdeviceFfiError *ffiError = debug_proxy_send_command(debugProxy, command, &response);
    debugserver_command_free(command);
    
    if (ffiError) {
        if (error) *error = MakeFFIError(DebugCommandSendFailed, ffiError);
        
        idevice_error_free(ffiError);
        if (response) idevice_string_free(response);
        return NO;
    }
    
    if (responseOut) *responseOut = response ? [NSString stringWithUTF8String:response] : nil;
    if (response) idevice_string_free(response);
    
    return YES;
}

static BOOL forwardSignalStop(DebugProxyHandle *debugProxy, NSString *signal, NSString *threadID, NSError **error) {
    NSString *continueCommand = [NSString stringWithFormat:@"vCont;S%@:%@", signal, threadID];
    NSString *stopResponse = nil;
    return sendDebugCommand(debugProxy, continueCommand, &stopResponse, error);
}

static BOOL writeRegisterValue(DebugProxyHandle *debugProxy, NSString *registerName, uint64_t value, NSString *threadID, NSError **error) {
    NSString *command = [NSString stringWithFormat:@"P%@=%@;thread:%@;", registerName, encodeLittleEndianHex64(value), threadID];
    return sendDebugCommand(debugProxy, command, NULL, error);
}

NSString *configureNoAckMode(DebugProxyHandle *debugProxy) {
    for (NSUInteger ackCount = 0; ackCount < 2; ackCount++) {
        IdeviceFfiError *ffiError = debug_proxy_send_ack(debugProxy);
        if (ffiError) idevice_error_free(ffiError);
    }
    
    NSString *response = nil;
    sendDebugCommand(debugProxy, @"QStartNoAckMode", &response, NULL);
    debug_proxy_set_ack_mode(debugProxy, 0);
    return response;
}

BOOL connectDebugSession(DeviceProvider *provider, DebugSession *session, NSError **error) {
    retainDeviceProvider(provider);
    session->provider = provider;
    
    IdeviceFfiError *ffiError = remote_server_connect_rsd(provider->adapter, provider->handshake, &session->remoteServer);
    if (ffiError) {
        if (error) *error = MakeFFIError(RemoteServerConnectFailed, ffiError);
        idevice_error_free(ffiError);
        freeDebugSession(session);
        return NO;
    }
    
    ffiError = debug_proxy_connect_rsd(provider->adapter, provider->handshake, &session->debugProxy);
    if (ffiError) {
        if (error) *error = MakeFFIError(DebugProxyConnectFailed, ffiError);
        idevice_error_free(ffiError);
        freeDebugSession(session);
        return NO;
    }
    
    return YES;
}

static BOOL prepareMemoryRegion(DebugProxyHandle *debugProxy, uint64_t startAddress, uint64_t regionSize, NSError **error) {
    uint64_t endAddress = startAddress + (regionSize == 0 ? 0x4000 : regionSize);
    uint64_t batchSize = 128 * 0x4000;
    
    for (uint64_t batchAddress = startAddress; batchAddress < endAddress; batchAddress += batchSize) {
        NSMutableData *packets = [NSMutableData data];
        NSUInteger packetCount = 0;
        
        for (uint64_t currentAddress = batchAddress; currentAddress < MIN(endAddress, batchAddress + batchSize); currentAddress += 0x4000) {
            NSString *command = [NSString stringWithFormat:@"M%09llx,1:69", currentAddress];
            uint8_t checksum = 0;
            for (NSUInteger index = 0; index < command.length; index++) checksum += [command characterAtIndex:index];
            
            [packets appendData:[[NSString stringWithFormat:@"$%@#%02x", command, checksum] dataUsingEncoding:NSASCIIStringEncoding]];
            packetCount++;
        }
        
        IdeviceFfiError *ffiError = debug_proxy_send_raw(debugProxy, packets.bytes, packets.length);
        if (ffiError) {
            if (error) *error = MakeFFIError(DebugCommandSendFailed, ffiError);
            idevice_error_free(ffiError);
            return NO;
        }
        
        for (NSUInteger index = 0; index < packetCount; index++) {
            char *response = NULL;
            ffiError = debug_proxy_read_response(debugProxy, &response);
            if (response) idevice_string_free(response);
            
            if (ffiError) {
                if (error) *error = MakeFFIError(DebugCommandSendFailed, ffiError);
                idevice_error_free(ffiError);
                return NO;
            }
        }
    }
    
    return YES;
}

BOOL detachDebuggerSession(DebugProxyHandle *debugProxy, int32_t pid) {
    NSString *detachResponse = nil;
    NSError *detachError = nil;
    if (sendDebugCommand(debugProxy, @"D", &detachResponse, &detachError)) {
        logger([NSString stringWithFormat:@"Detach response for pid %d: %@", pid, detachResponse ?: @"<no response>"]);
        return YES;
    }
    
    if (!isNotConnectedError(detachError)) {
        logger([NSString stringWithFormat:@"Detach failed for pid %d: %@", pid, detachError.localizedDescription ?: @"detach failed"]);
    }
    return NO;
}

void runDebugService(int32_t pid, DebugSession *session) {
    if (!session) return;
    
    registerDebugSessionPID(pid);
    
    NSError *commandError = nil;
    BOOL exitPacketPresent = NO;
    BOOL detachedByCommand = NO;
    
    while (YES) {
        @autoreleasepool {
            NSString *stopResponse = nil;
            commandError = nil;
            
            if (shouldDetachDebugSessionPID(pid)) {
                detachedByCommand = detachDebuggerSession(session->debugProxy, pid);
                if (detachedByCommand) break;
            }
            
            if (!sendDebugCommand(session->debugProxy, @"c", &stopResponse, &commandError)) {
                if (!isNotConnectedError(commandError)) logger([NSString stringWithFormat:@"Debug loop ended for pid %d: %@", pid, commandError.localizedDescription ?: @"continue failed"]);
                break;
            }
            
            if ([stopResponse hasPrefix:@"W"] || [stopResponse hasPrefix:@"X"]) {
                exitPacketPresent = YES;
                logger([NSString stringWithFormat:@"Target exited for pid %d with packet %@", pid, stopResponse]);
                break;
            }
            
            NSString *threadID = packetField(stopResponse, @"thread");
            NSString *pcField = packetField(stopResponse, @"20");
            NSString *x16Field = packetField(stopResponse, @"10");
            if (!threadID || !pcField || !x16Field) continue;
            
            uint64_t pc = parseLittleEndianHex64(pcField);
            uint64_t x16 = parseLittleEndianHex64(x16Field);
            
            NSString *instructionResponse = nil;
            NSString *readInstruction = [NSString stringWithFormat:@"m%llx,4", pc];
            if (!sendDebugCommand(session->debugProxy, readInstruction, &instructionResponse, &commandError)) instructionResponse = nil;
            
            uint32_t instruction = (uint32_t)parseLittleEndianHex64(instructionResponse ?: @"");
            if (instructionResponse.length == 0 || !instructionIsBreakpoint(instruction)) {
                NSString *signal = packetSignal(stopResponse);
                
                // continue with signal
                if (signal && !forwardSignalStop(session->debugProxy, signal, threadID, &commandError)) break;
                continue;
            }
            
            uint16_t breakpointImmediate = (instruction >> 5) & 0xffff;
            if (breakpointImmediate != 0xf00d) continue;
            
            NSString *x0Field = packetField(stopResponse, @"00");
            NSString *x1Field = packetField(stopResponse, @"01");
            if (!x0Field || !x1Field) continue;
            
            uint64_t x0 = parseLittleEndianHex64(x0Field);
            uint64_t x1 = parseLittleEndianHex64(x1Field);
            
            // jump over breakpoint
            if (!writeRegisterValue(session->debugProxy, @"20", pc + 4, threadID, &commandError)) break;
            if (x16 != 1 || x0 == 0) continue;
            
            if (!prepareMemoryRegion(session->debugProxy, x0, x1, &commandError)) break;
            if (!writeRegisterValue(session->debugProxy, @"00", x0, threadID, &commandError)) break;
        }
    }
    
    if (!exitPacketPresent && !detachedByCommand) {
        detachedByCommand = detachDebuggerSession(session->debugProxy, pid);
    }
    
    unregisterDebugSessionPID(pid);
    freeDebugSession(session);
    free(session);
}

static DeviceProvider *createDeviceProviderForTunnel(AdapterHandle *adapter, RsdHandshakeHandle *handshake, HeartbeatClientHandle *heartbeatClient, NSError **error) {
    DeviceProvider *provider = calloc(1, sizeof(*provider));
    if (!provider) {
        heartbeat_client_free(heartbeatClient);
        rsd_handshake_free(handshake);
        adapter_free(adapter);
        if (error) *error = MakeError(DeviceProviderAllocationFailed);
        return NULL;
    }
    
    provider->adapter = adapter;
    provider->handshake = handshake;
    provider->heartbeatClient = heartbeatClient;
    atomic_init(&provider->referenceCount, 1);
    
    startHeartbeat(provider);
    
    return provider;
}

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

DeviceProvider *createDeviceProvider(NSString *pairingFilePath, NSString *targetAddress, NSError **error) {
    if (![[NSFileManager defaultManager] fileExistsAtPath:pairingFilePath]) {
        if (error) *error = MakeError(PairingFileMissing);
        return NULL;
    }
    
    RpPairingFileHandle *rpPairingFile = NULL;
    IdeviceFfiError *ffiError = rp_pairing_file_read(pairingFilePath.fileSystemRepresentation, &rpPairingFile);
    if (ffiError) {
        if (error) *error = MakeFFIError(PairingFileReadFailed, ffiError);
        idevice_error_free(ffiError);
        return NULL;
    }
    
    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_family = AF_INET;
    address.sin_port = htons(rppairingPort);
    
    if (inet_pton(AF_INET, targetAddress.UTF8String, &address.sin_addr) != 1) {
        rp_pairing_file_free(rpPairingFile);
        if (error) *error = MakeError(InvalidTargetAddress);
        return NULL;
    }
    
    AdapterHandle *adapter = NULL;
    RsdHandshakeHandle *handshake = NULL;
    ffiError = tunnel_create_rppairing((const struct sockaddr *)&address, (socklen_t)sizeof(address), "Reynard", rpPairingFile, NULL, NULL, &adapter, &handshake);
    rp_pairing_file_free(rpPairingFile);
    
    if (ffiError || !adapter || !handshake) {
        if (error) *error = MakeFFIError(TunnelCreateFailed, ffiError);
        if (ffiError) idevice_error_free(ffiError);
        if (handshake) rsd_handshake_free(handshake);
        if (adapter) adapter_free(adapter);
        return NULL;
    }
    
    HeartbeatClientHandle *heartbeatClient = NULL;
    ffiError = heartbeat_connect_rsd(adapter, handshake, &heartbeatClient);
    if (ffiError) {
        if (error) *error = MakeFFIError(HeartbeatConnectFailed, ffiError);
        idevice_error_free(ffiError);
        rsd_handshake_free(handshake);
        adapter_free(adapter);
        return NULL;
    }
    
    uint64_t nextInterval = 0;
    ffiError = heartbeat_get_marco(heartbeatClient, 2, &nextInterval);
    if (!ffiError) ffiError = heartbeat_send_polo(heartbeatClient);
    if (ffiError) idevice_error_free(ffiError);
    
    return createDeviceProviderForTunnel(adapter, handshake, heartbeatClient, error);
}

void freeDebugSession(DebugSession *session) {
    if (session->debugProxy) { debug_proxy_free(session->debugProxy); session->debugProxy = NULL; }
    if (session->remoteServer) { remote_server_free(session->remoteServer); session->remoteServer = NULL; }
    if (session->provider) { releaseDeviceProvider(session->provider); session->provider = NULL; }
}

void retainDeviceProvider(DeviceProvider *provider) {
    atomic_fetch_add(&provider->referenceCount, 1);
}

void releaseDeviceProvider(DeviceProvider *provider) {
    if (!provider || atomic_fetch_sub(&provider->referenceCount, 1) > 1) return;
    
    if (provider->heartbeatClient) { heartbeat_client_free(provider->heartbeatClient); provider->heartbeatClient = NULL; }
    if (provider->handshake) { rsd_handshake_free(provider->handshake); provider->handshake = NULL; }
    if (provider->adapter) { adapter_free(provider->adapter); provider->adapter = NULL; }
    free(provider);
}

// MARK: Developer Disk Image Mounting

static NSURL *ddiDirectoryURL(NSError **error) {
    NSURL *applicationSupportDirectory = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    if (!applicationSupportDirectory) {
        if (error) *error = MakeError(DDIMountPathResolveFailed);
        return nil;
    }
    
    return [applicationSupportDirectory URLByAppendingPathComponent:@"DDI" isDirectory:YES];
}

static BOOL isLegacyDDIMounted(DeviceProvider *provider, BOOL *mountedOut, NSError **error) {
    ImageMounterHandle *mounterClient = NULL;
    plist_t *devices = NULL;
    size_t deviceCount = 0;
    IdeviceFfiError *ffiError = image_mounter_connect_rsd(provider->adapter, provider->handshake, &mounterClient);
    if (ffiError) {
        if (error) *error = MakeFFIError(ImageMounterConnectFailed, ffiError);
        idevice_error_free(ffiError);
        return NO;
    }
    
    ffiError = image_mounter_copy_devices(mounterClient, &devices, &deviceCount);
    if (ffiError) {
        if (error) *error = MakeFFIError(DDIMountStateQueryFailed, ffiError);
        idevice_error_free(ffiError);
        image_mounter_free(mounterClient);
        return NO;
    }
    
    if (devices) {
        for (size_t index = 0; index < deviceCount; index++) {
            if (devices[index]) plist_free(devices[index]);
        }
        idevice_data_free((uint8_t *)devices, deviceCount * sizeof(plist_t));
    }
    image_mounter_free(mounterClient);
    
    if (mountedOut) *mountedOut = deviceCount > 0;
    return YES;
}

static NSData *ddiFileData(NSURL *ddiDirectory, NSString *fileName, NSError **error) {
    NSURL *fileURL = [ddiDirectory URLByAppendingPathComponent:fileName isDirectory:NO];
    NSData *data = [NSData dataWithContentsOfURL:fileURL options:NSDataReadingMappedIfSafe error:NULL];
    if (!data || data.length == 0) {
        if (error) *error = MakeError(DDIFileReadFailed);
        return nil;
    }
    return data;
}

static BOOL mountPersonalizedDDI(DeviceProvider *provider, NSURL *ddiDirectory, NSError **error) {
    NSData *imageData = ddiFileData(ddiDirectory, @"Image.dmg", error);
    if (!imageData) return NO;
    
    NSData *trustCacheData = ddiFileData(ddiDirectory, @"Image.dmg.trustcache", error);
    if (!trustCacheData) return NO;
    
    NSData *manifestData = ddiFileData(ddiDirectory, @"BuildManifest.plist", error);
    if (!manifestData) return NO;
    
    LockdowndClientHandle *lockdownClient = NULL;
    ImageMounterHandle *mounterClient = NULL;
    plist_t chipIDNode = NULL;
    uint64_t uniqueChipID = 0;
    BOOL success = NO;
    
    IdeviceFfiError *ffiError = lockdownd_connect_rsd(provider->adapter, provider->handshake, &lockdownClient);
    if (ffiError) {
        if (error) *error = MakeFFIError(LockdowndConnectFailed, ffiError);
        goto cleanup;
    }
    
    ffiError = lockdownd_get_value(lockdownClient, "UniqueChipID", NULL, &chipIDNode);
    if (ffiError) {
        if (error) *error = MakeFFIError(UniqueChipIDReadFailed, ffiError);
        goto cleanup;
    }
    
    if (chipIDNode) plist_get_uint_val(chipIDNode, &uniqueChipID);
    if (uniqueChipID == 0) {
        if (error) *error = MakeError(UniqueChipIDInvalid);
        goto cleanup;
    }
    
    ffiError = image_mounter_connect_rsd(provider->adapter, provider->handshake, &mounterClient);
    if (ffiError) {
        if (error) *error = MakeFFIError(ImageMounterConnectFailed, ffiError);
        goto cleanup;
    }
    
    ffiError = image_mounter_mount_personalized_rsd(mounterClient, provider->adapter, provider->handshake, imageData.bytes, imageData.length, trustCacheData.bytes, trustCacheData.length, manifestData.bytes, manifestData.length, NULL, uniqueChipID);
    if (ffiError) {
        if (error) *error = MakeFFIError(ModernDDIMountFailed, ffiError);
        goto cleanup;
    }
    
    success = YES;
    
cleanup:
    if (ffiError) idevice_error_free(ffiError);
    if (chipIDNode) plist_free(chipIDNode);
    if (mounterClient) image_mounter_free(mounterClient);
    if (lockdownClient) lockdownd_client_free(lockdownClient);
    return success;
}

BOOL ensureDDIMounted(DeviceProvider *provider, NSError **error) {
    if (!provider || !provider->adapter || !provider->handshake) {
        if (error) *error = MakeError(DeviceProviderCreateFailed);
        return NO;
    }
    
    InstalledCryptexC *installedCryptex = NULL;
    Cryptex1AssetsHandle *assets = NULL;
    IdeviceFfiError *queryError = NULL;
    NSURL *ddiDirectory = nil;
    NSError *legacyError = nil;
    BOOL usesCryptexDDI = NO;
    BOOL cryptexQuerySucceeded = NO;
    BOOL legacyMounted = NO;
    BOOL success = NO;
    
    if (@available(iOS 26.4, *)) {
        usesCryptexDDI = YES;
        queryError = cryptexd_installed_ddi(provider->adapter, provider->handshake, &installedCryptex);
        cryptexQuerySucceeded = queryError == NULL;
        if (cryptexQuerySucceeded && installedCryptex) {
            success = YES;
            goto cleanup;
        }
    }
    
    if (isLegacyDDIMounted(provider, &legacyMounted, &legacyError)) {
        if (legacyMounted) {
            success = YES;
            goto cleanup;
        }
    } else if (!cryptexQuerySucceeded) {
        if (error) *error = queryError ? MakeFFIError(DDIMountStateQueryFailed, queryError) : legacyError;
        goto cleanup;
    }
    
    ddiDirectory = ddiDirectoryURL(error);
    if (!ddiDirectory) goto cleanup;
    
    if (!usesCryptexDDI) {
        success = mountPersonalizedDDI(provider, ddiDirectory, error);
        goto cleanup;
    }
    
    IdeviceFfiError *ffiError = cryptex1_assets_load(ddiDirectory.fileSystemRepresentation, &assets);
    if (ffiError) {
        if (error) *error = MakeFFIError(DDIFileReadFailed, ffiError);
        idevice_error_free(ffiError);
        goto cleanup;
    }
    
    if (!assets) {
        if (error) *error = MakeError(DDIFileReadFailed);
        goto cleanup;
    }
    
    ffiError = cryptexd_install_ddi(provider->adapter, provider->handshake, assets, NULL);
    if (ffiError) {
        if (error) *error = MakeFFIError(ModernDDIMountFailed, ffiError);
        idevice_error_free(ffiError);
        goto cleanup;
    }
    
    success = YES;
    
cleanup:
    if (queryError) idevice_error_free(queryError);
    if (installedCryptex) cryptexd_free_installed_cryptex(installedCryptex);
    if (assets) cryptex1_assets_free(assets);
    return success;
}
