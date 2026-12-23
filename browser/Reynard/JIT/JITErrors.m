//
//  JITErrors.m
//  Reynard
//
//  Created by Minh Ton on 22/3/26.
//

#import "JITErrors.h"
#import "IdeviceFFI.h"

NSErrorDomain const ErrorDomain = @"Reynard.JIT";
NSString *const ErrorCategory = @"ErrorCategory";

NSString *ErrorDescription(ErrorCode code) {
    switch (code) {
        case PairingFileMissing:
            return @"Pairing file was not found.";
        case InvalidTargetAddress:
            return @"Target address is invalid.";
        case DeviceProviderAllocationFailed:
            return @"Failed to allocate device provider.";
        case DeviceProviderCreateFailed:
            return @"Failed to create device provider.";
        case PairingFileReadFailed:
            return @"Failed to read pairing file for provider.";
        case HeartbeatConnectFailed:
            return @"Failed to connect heartbeat service.";
        case LockdowndConnectFailed:
            return @"Failed to connect lockdownd service over RSD.";
        case ProcessControlCreateFailed:
            return @"Failed to create process control client.";
        case RemoteServerConnectFailed:
            return @"Failed to connect remote server.";
        case DebugProxyConnectFailed:
            return @"Failed to connect debug proxy.";
        case AttachDebugProxyFailed:
            return @"Failed to attach debug proxy.";
        case SessionAllocationFailed:
            return @"Failed to allocate debug session.";
        case DebugCommandCreateFailed:
            return @"Failed to create debug command.";
        case DebugCommandSendFailed:
            return @"Failed to send debug command.";
        case DDIMountPathResolveFailed:
            return @"Unable to resolve the DDI directory path.";
        case DDIFileReadFailed:
            return @"Failed to read required DDI files from disk.";
        case ImageMounterConnectFailed:
            return @"Failed to connect MobileImageMounter service.";
        case DDIMountStateQueryFailed:
            return @"Failed to query current DDI mount state.";
        case UniqueChipIDReadFailed:
            return @"Failed to read UniqueChipID from lockdownd over RSD.";
        case UniqueChipIDInvalid:
            return @"UniqueChipID value is invalid.";
        case ModernDDIMountFailed:
            return @"Failed to mount Developer Disk Image.";
        case TunnelCreateFailed:
            return @"Failed to create RPPairing tunnel.";
        case TSPtraceHelperMissing:
            return @"Bundled ptrace_jit is missing or not executable.";
        case TSPtraceHelperAttachFailed:
            return @"ptrace_jit failed to attach to the child process.";
        case TSPtraceHelperTerminated:
            return @"ptrace_jit terminated before it could attach to the child process.";
        case LocalPortConnectFailed:
            return @"Failed to connect to the device over its local address.";
        case LockdownServiceStartFailed:
            return @"Failed to start service through lockdownd.";
        case LockdownTunnelCreateFailed:
            return @"Failed to create lockdown tunnel.";
    }
    
    return @"Unknown error.";
}

ErrorGroup ErrorGroupForCode(ErrorCode code) {
    switch (code) {
        case PairingFileMissing:
        case PairingFileReadFailed:
            return ErrorGroupPairing;
        case InvalidTargetAddress:
        case DeviceProviderAllocationFailed:
        case DeviceProviderCreateFailed:
        case HeartbeatConnectFailed:
        case DDIMountPathResolveFailed:
        case DDIFileReadFailed:
        case ImageMounterConnectFailed:
            return ErrorGroupSharedSetup;
        case LockdowndConnectFailed:
        case ProcessControlCreateFailed:
        case RemoteServerConnectFailed:
        case DebugProxyConnectFailed:
        case AttachDebugProxyFailed:
        case SessionAllocationFailed:
        case UniqueChipIDReadFailed:
        case UniqueChipIDInvalid:
        case ModernDDIMountFailed:
        case TunnelCreateFailed:
        case LocalPortConnectFailed:
        case LockdownServiceStartFailed:
        case LockdownTunnelCreateFailed:
            return ErrorGroupModernPath;
        case TSPtraceHelperMissing:
        case TSPtraceHelperAttachFailed:
        case TSPtraceHelperTerminated:
            return ErrorGroupTrollStore;
        case DebugCommandCreateFailed:
        case DebugCommandSendFailed:
        case DDIMountStateQueryFailed:
            return ErrorGroupProtocol;
    }
    
    return ErrorGroupUnknown;
}

NSError *MakeError(ErrorCode code) {
    return MakeFFIError(code, NULL);
}

NSError *MakeFFIError(ErrorCode code, IdeviceFfiError *ffiError) {
    NSString *description = ErrorDescription(code);
    if (ffiError && ffiError->message) description = [NSString stringWithFormat:@"%@ (%s)", description, ffiError->message];
    
    return [NSError errorWithDomain:ErrorDomain
                               code:code
                           userInfo:@{
        NSLocalizedDescriptionKey: description,
        ErrorCategory: @(ErrorGroupForCode(code)),
    }];
}
