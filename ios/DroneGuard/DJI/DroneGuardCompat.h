//
//  DroneGuardCompat.h
//  DroneGuard
//
//  Kompatibilitaetsschicht zwischen Swift und dem DJI MSDK.
//
//  Zwei Aufgaben:
//
//  1. Die YUV-Frames des VideoPreviewers in CVPixelBuffer umrechnen.
//     Das passiert bewusst in Objective-C: dort ist die exakte
//     Speichersemantik der C-Struktur `VideoFrameYUV` (Ebenen-Pointer,
//     Fast-Upload-Pointer, Slice-Angaben) direkt aus dem Header ablesbar.
//     In Swift muesste man sich stattdessen auf die Import-Regeln des
//     Objective-C-Bridging verlassen.
//
//  2. Stellen kapseln, an denen der Swift-Importer den Namen nicht
//     eindeutig vorhersagbar macht. Die Fabrik fuer `DJIGimbalRotation`
//     ist ein Beispiel: aus `gimbalRotationWithPitchValue:rollValue:...`
//     wird in Swift je nach Kontext `gimbalRotation(...)` oder
//     `rotation(...)`. Mit `NS_SWIFT_NAME` ist der Swift-Name fest
//     verdrahtet.
//
//  Die Datei ist ueber die Bridging-Header in Swift sichtbar.
//

#import <Foundation/Foundation.h>
#import <CoreVideo/CoreVideo.h>

#import "DJIWidget/DJIWidget.h"
#import "DJISDK/DJISDK.h"

NS_ASSUME_NONNULL_BEGIN

#pragma mark - Video-Frame-Bridge

/// Nimmt die dekodierten YUV-Frames des `DJIVideoPreviewer` entgegen und
/// liefert sie als `CVPixelBuffer` (YUV420 bi-planar) weiter.
///
/// Der `VideoFrameProcessor` wird direkt vom Decoder-Thread aufgerufen. Der
/// uebergebene `CVPixelBuffer` ist deshalb nur fuer die Dauer des Aufrufs
/// gueltig - wer ihn behalten will, muss ihn kopieren oder behalten.
///
/// Die Konformitaet zu `VideoFrameProcessor` steht bewusst *hier* und nicht
/// nur in der Implementierung: nur so sieht der Swift-Compiler, dass der
/// Bridge ein gueltiger Frame-Processor ist und akzeptiert ihn bei
/// `registFrameProcessor:`.
@interface DGFrameBridge : NSObject <VideoFrameProcessor>

/// - Parameter handler: wird synchron im Decoder-Thread aufgerufen.
///   `frameType` entspricht `VPFrameType` (0 = planar, 1 = semi-planar).
- (instancetype)initWithHandler:(void (^)(CVPixelBufferRef pixelBuffer,
                                          int32_t width,
                                          int32_t height,
                                          uint8_t frameType))handler
    NS_DESIGNATED_INITIALIZER;

- (instancetype)init NS_UNAVAILABLE;

@end

#pragma mark - Kompatibilitaets-Fabriken

/// Kapselt Stellen, an denen der Swift-Importer den Namen nicht eindeutig
/// vorhersagbar macht.
@interface DroneGuardCompat : NSObject

/// Baut eine `DJIGimbalRotation`.
///
/// - Parameters:
///   - pitch: Neigung in Grad (nil = Achse unveraendert).
///   - roll: Rollwinkel in Grad (nil = Achse unveraendert).
///   - yaw: Gierwinkel in Grad (nil = Achse unveraendert).
///   - time: Dauer der Bewegung in Sekunden.
///   - mode: `DJIGimbalRotationMode` als Rohwert (0 = relativ, 1 = absolut).
///   - ignore: `YES`, wenn die App das Gimbal steuern darf.
+ (nonnull DJIGimbalRotation *)makeGimbalRotationWithPitch:(nullable NSNumber *)pitch
                                                     roll:(nullable NSNumber *)roll
                                                      yaw:(nullable NSNumber *)yaw
                                                     time:(NSTimeInterval)time
                                                     mode:(NSInteger)mode
                                                   ignore:(BOOL)ignore
    NS_SWIFT_NAME(makeGimbalRotation(pitch:roll:yaw:time:mode:ignore:));

/// Dreht das Gimbal auf eine vorgegebene Lage.
///
/// Der Swift-Importer macht aus `rotateWithRotation:withCompletion:` je nach
/// Kontext `rotate(_:completion:)` oder `rotate(withRotation:completion:)`.
/// Diese Kapselung legt den Namen fest.
+ (void)rotateGimbal:(nonnull DJIGimbal *)gimbal
           rotation:(nonnull DJIGimbalRotation *)rotation
          completion:(nullable DJICompletionBlock)completion
    NS_SWIFT_NAME(rotate(gimbal:rotation:completion:));

/// Sendet Virtual-Stick-Daten an den Flugcontroller.
///
/// Achtung: `sendVirtualStickFlightControlData:withCompletion:` verliert im
/// Swift-Importer den Typnamen aus dem Basisnamen. Der Typ
/// `DJIVirtualStickFlightControlData` bildet das Ende des Basisnamens, also
/// heisst der importierte Name `send(_:withCompletion:)` - und nicht etwa
/// `sendVirtualStickFlightControlData(_:withCompletion:)`. Der Name wird
/// hier fest verdrahtet.
+ (void)sendVirtualStickData:(DJIVirtualStickFlightControlData)data
                  toController:(nonnull DJIFlightController *)controller
                   completion:(nullable DJICompletionBlock)completion
    NS_SWIFT_NAME(sendVirtualStick(data:to:completion:));

/// Startet die Rueckkehr zum Startpunkt.
///
/// `startGoHomeWithCompletion:` ist ein einstelliger Selektor, dessen Name
/// der Swift-Importer unterschiedlich importieren kann. Fest verdrahtet.
+ (void)startGoHomeWithController:(nonnull DJIFlightController *)controller
                       completion:(nullable DJICompletionBlock)completion
    NS_SWIFT_NAME(startGoHome(controller:completion:));

/// Bricht die Rueckkehr ab.
+ (void)cancelGoHomeWithController:(nonnull DJIFlightController *)controller
                         completion:(nullable DJICompletionBlock)completion
    NS_SWIFT_NAME(cancelGoHome(controller:completion:));

/// Loest ein Foto aus.
///
/// `startShootPhotoWithCompletion:` - gleiches Problem wie bei der Rueckkehr.
+ (void)startShootPhotoWithCamera:(nonnull DJICamera *)camera
                         completion:(nullable DJICompletionBlock)completion
    NS_SWIFT_NAME(startShootPhoto(camera:completion:));

@end

NS_ASSUME_NONNULL_END
