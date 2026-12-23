//
//  JITSupport.h
//  Reynard
//
//  Created by Minh Ton on 11/3/2026.
//

@import Foundation;

#import "IdeviceFFI.h"

NS_ASSUME_NONNULL_BEGIN

typedef struct DeviceProvider DeviceProvider;

typedef struct {
    RemoteServerHandle *remoteServer;
    DebugProxyHandle *debugProxy;
} DebugSession;

dispatch_queue_t debugServiceQueue(void);
dispatch_queue_t debugSessionStateQueue(void);
NSMutableSet<NSNumber *> *activeDebugSessionPIDs(void);
NSMutableSet<NSNumber *> *detachRequestedDebugSessionPIDs(void);

DeviceProvider *_Nullable createDeviceProvider(
                                               NSString *pairingFilePath, NSString *targetAddress,
                                               NSError *_Nullable *_Nullable error);
DeviceProvider *_Nullable createDeviceProviderForTunnel(
                                                        AdapterHandle *adapter, RsdHandshakeHandle *handshake,
                                                        HeartbeatClientHandle *heartbeatClient,
                                                        NSError *_Nullable *_Nullable error);
BOOL ensureDDIMounted(DeviceProvider *provider,
                      NSError *_Nullable *_Nullable error);

BOOL sendDebugCommand(DebugProxyHandle *debugProxy, NSString *commandString,
                      NSString *_Nullable *_Nullable responseOut,
                      NSError *_Nullable *_Nullable error);
NSString *_Nullable configureNoAckMode(DebugProxyHandle *debugProxy);
BOOL connectDebugSession(DeviceProvider *provider, DebugSession *session,
                         NSError *_Nullable *_Nullable error);
BOOL detachDebuggerSession(DebugProxyHandle *debugProxy, int32_t pid);

void runDebugService(int32_t pid, DebugSession *session);

void freeDebugSession(DebugSession *session);
void freeDeviceProvider(DeviceProvider *_Nullable provider);

NS_ASSUME_NONNULL_END
