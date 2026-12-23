//
//  JITErrors.h
//  Reynard
//
//  Created by Minh Ton on 22/3/26.
//

@import Foundation;

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSErrorDomain const ErrorDomain;

FOUNDATION_EXPORT NSString *const ErrorCategory;

typedef struct IdeviceFfiError IdeviceFfiError;

typedef NS_ENUM(NSInteger, ErrorGroup) {
    ErrorGroupUnknown = 0,
    ErrorGroupSharedSetup = 1,
    ErrorGroupModernPath = 2,
    ErrorGroupPairing = 3,
    ErrorGroupProtocol = 4,
    ErrorGroupTrollStore = 5,
};

typedef NS_ERROR_ENUM(ErrorDomain, ErrorCode){
    // Pairing and bootstrap setup
    PairingFileMissing = -1,
    InvalidTargetAddress = -2,
    DeviceProviderAllocationFailed = -3,
    DeviceProviderCreateFailed = -4,
    PairingFileReadFailed = -5,
    HeartbeatConnectFailed = -6,
    
    // RSD service bootstrap
    LockdowndConnectFailed = -7,
    
    // Attach
    ProcessControlCreateFailed = -8,
    RemoteServerConnectFailed = -9,
    DebugProxyConnectFailed = -10,
    AttachDebugProxyFailed = -11,
    SessionAllocationFailed = -12,
    
    // Protocol handling and command execution
    DebugCommandCreateFailed = -13,
    DebugCommandSendFailed = -14,
    
    // Developer Disk Image mounting
    DDIMountPathResolveFailed = -15,
    DDIFileReadFailed = -16,
    ImageMounterConnectFailed = -17,
    DDIMountStateQueryFailed = -18,
    UniqueChipIDReadFailed = -19,
    UniqueChipIDInvalid = -20,
    ModernDDIMountFailed = -21,
    
    // RPPairing tunnel
    TunnelCreateFailed = -22,
    
    // TrollStore ptrace attach path
    TSPtraceHelperMissing = -23,
    TSPtraceHelperAttachFailed = -24,
    TSPtraceHelperTerminated = -25,
    
    // Lockdown tunnel
    LocalPortConnectFailed = -26,
    LockdownServiceStartFailed = -27,
    LockdownTunnelCreateFailed = -28,
};

NSString *ErrorDescription(ErrorCode code);
ErrorGroup ErrorGroupForCode(ErrorCode code);
NSError *MakeError(ErrorCode code);
NSError *MakeFFIError(ErrorCode code, IdeviceFfiError *_Nullable ffiError);

NS_ASSUME_NONNULL_END
