//
//  LockdownTunnel.h
//  Reynard
//
//  Created by Minh Ton on 23/12/26.
//

@import Foundation;

#import "JITSupport.h"

NS_ASSUME_NONNULL_BEGIN

DeviceProvider *_Nullable createLockdownDeviceProvider(
                                                       NSString *pairingFilePath,
                                                       NSError *_Nullable *_Nullable error);

NS_ASSUME_NONNULL_END
