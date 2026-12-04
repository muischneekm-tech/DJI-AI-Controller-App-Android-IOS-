import Foundation
import DJISDK

/// Rohwerte der MSDK-Enums, mit denen die App arbeitet.
///
/// Warum nicht die importierten Fallnamen: Der Swift-Importer leitet die
/// Fallnamen aus dem gemeinsamen Praefix des Objective-C-Enums ab. Cases,
/// deren Restname mit einer Ziffer beginnt - etwa `DJICameraVideoResolution1920x1080` -
/// werden dadurch instabil importiert (mit fuehrendem `_`). Deshalb werden
/// alle Enums hier ausdruecklich ueber ihre Rohwerte erzeugt; der Rohwert
/// steht jeweils im Kommentar und ist damit gegen das MSDK-Header
/// nachpruefbar.
///
/// Quelle: `DJISDK.framework/Headers/DJICameraSettingsDef.h`,
/// `DJICameraSettingsDef.h`, `DJIGimbalBaseTypes.h`, `DJIActiveTrackMission.h`
/// (MSDK 4.16.2).
///
/// Jeder Rohwert in dieser Datei ist gegen das jeweilige MSDK-Header
/// geprueft. Die Fallnamen des Swift-Imports sind dagegen *nicht*
/// vorhersagbar - DJIs eigener Swift-Sample importiert
/// `DJICameraPhotoAspectRatioUnknown` als `.ratioUnknown` und
/// `DJICameraModeUnknown` als `.unknown`, also mit unterschiedlich langer
/// Praefix-Abschneidung je nach Enum.

// MARK: - Kamera

extension DJICameraMode {
    /// `DJICameraModeShootPhoto` (0x00)
    static let rawShootPhoto = DJICameraMode(rawValue: 0x00)!
    /// `DJICameraModeRecordVideo` (0x01)
    static let rawRecordVideo = DJICameraMode(rawValue: 0x01)!
    /// `DJICameraModePlayback` (0x02)
    static let rawPlayback = DJICameraMode(rawValue: 0x02)!
}

extension DJIFlatCameraMode {
    /// `DJIFlatCameraModeVideoNormal` (0)
    static let rawVideoNormal = DJIFlatCameraMode(rawValue: 0)!
    /// `DJIFlatCameraModePhotoTimeLapse` (1)
    static let rawPhotoTimeLapse = DJIFlatCameraMode(rawValue: 1)!
    /// `DJIFlatCameraModePhotoAEB` (2)
    static let rawPhotoAEB = DJIFlatCameraMode(rawValue: 2)!
    /// `DJIFlatCameraModeVideoHDR` (3)
    static let rawVideoHDR = DJIFlatCameraMode(rawValue: 3)!
    /// `DJIFlatCameraModePhotoSingle` (4)
    static let rawPhotoSingle = DJIFlatCameraMode(rawValue: 4)!
    /// `DJIFlatCameraModePhotoBurst` (5)
    static let rawPhotoBurst = DJIFlatCameraMode(rawValue: 5)!
    /// `DJIFlatCameraModePhotoHDR` (6)
    static let rawPhotoHDR = DJIFlatCameraMode(rawValue: 6)!
    /// `DJIFlatCameraModePhotoInterval` (7)
    static let rawPhotoInterval = DJIFlatCameraMode(rawValue: 7)!
    /// `DJIFlatCameraModePhotoPanorama` (9)
    static let rawPhotoPanorama = DJIFlatCameraMode(rawValue: 9)!
    /// `DJIFlatCameraModeSlowMotion` (13)
    static let rawSlowMotion = DJIFlatCameraMode(rawValue: 13)!
}

extension DJICameraShootPhotoMode {
    /// `DJICameraShootPhotoModeSingle` (0)
    static let rawSingle = DJICameraShootPhotoMode(rawValue: 0)!
    /// `DJICameraShootPhotoModeAEB` (3)
    static let rawAEB = DJICameraShootPhotoMode(rawValue: 3)!
    /// `DJICameraShootPhotoModeInterval` (4)
    static let rawInterval = DJICameraShootPhotoMode(rawValue: 4)!
    /// `DJICameraShootPhotoModeTimeLapse` (5)
    static let rawTimeLapse = DJICameraShootPhotoMode(rawValue: 5)!
    /// `DJICameraShootPhotoModePanorama` (8)
    static let rawPanorama = DJICameraShootPhotoMode(rawValue: 8)!
}

extension DJICameraVideoResolution {
    /// `DJICameraVideoResolution1920x1080` (5)
    static let raw1920x1080 = DJICameraVideoResolution(rawValue: 5)!
    /// `DJICameraVideoResolution2720x1530` (9)
    static let raw2720x1530 = DJICameraVideoResolution(rawValue: 9)!
}

extension DJICameraVideoFrameRate {
    /// `DJICameraVideoFrameRate25` (2)
    static let raw25 = DJICameraVideoFrameRate(rawValue: 2)!
    /// `DJICameraVideoFrameRate30` (4)
    static let raw30 = DJICameraVideoFrameRate(rawValue: 4)!
    /// `DJICameraVideoFrameRate60` (9)
    static let raw60 = DJICameraVideoFrameRate(rawValue: 9)!
}

extension DJICameraPhotoFileFormat {
    /// `DJICameraPhotoFileFormatJPEG` (1)
    static let rawJPEG = DJICameraPhotoFileFormat(rawValue: 1)!
}

extension DJICameraPhotoPanoramaMode {
    /// `DJICameraPhotoPanoramaMode3x1` (1)
    static let raw3x1 = DJICameraPhotoPanoramaMode(rawValue: 1)!
    /// `DJICameraPhotoPanoramaModeSphere` (2)
    static let rawSphere = DJICameraPhotoPanoramaMode(rawValue: 2)!
}

extension DJICameraPhotoAspectRatio {
    /// `DJICameraPhotoAspectRatio4_3` (0x00)
    static let raw4x3 = DJICameraPhotoAspectRatio(rawValue: 0x00)!
    /// `DJICameraPhotoAspectRatio16_9` (0x01)
    static let raw16x9 = DJICameraPhotoAspectRatio(rawValue: 0x01)!
}

extension DJICameraPhotoAEBCount {
    /// `DJICameraPhotoAEBCount3` (0x03)
    static let raw3 = DJICameraPhotoAEBCount(rawValue: 0x03)!
    /// `DJICameraPhotoAEBCount5` (0x05)
    static let raw5 = DJICameraPhotoAEBCount(rawValue: 0x05)!
    /// `DJICameraPhotoAEBCount7` (0x07)
    static let raw7 = DJICameraPhotoAEBCount(rawValue: 0x07)!
}

extension DJICameraExposureMode {
    /// `DJICameraExposureModeProgram` (0) - automatisch
    static let rawProgram = DJICameraExposureMode(rawValue: 0)!
    /// `DJICameraExposureModeShutterPriority` (1)
    static let rawShutterPriority = DJICameraExposureMode(rawValue: 1)!
    /// `DJICameraExposureModeAperturePriority` (2)
    static let rawAperturePriority = DJICameraExposureMode(rawValue: 2)!
    /// `DJICameraExposureModeManual` (3)
    static let rawManual = DJICameraExposureMode(rawValue: 3)!
}

extension DJICameraISO {
    /// `DJICameraISOAuto` (0)
    static let rawAuto = DJICameraISO(rawValue: 0)!
    /// `DJICameraISO100` (2)
    static let raw100 = DJICameraISO(rawValue: 2)!
    /// `DJICameraISO200` (3)
    static let raw200 = DJICameraISO(rawValue: 3)!
    /// `DJICameraISO400` (4)
    static let raw400 = DJICameraISO(rawValue: 4)!
    /// `DJICameraISO800` (5)
    static let raw800 = DJICameraISO(rawValue: 5)!
    /// `DJICameraISO1600` (6)
    static let raw1600 = DJICameraISO(rawValue: 6)!
    /// `DJICameraISO3200` (7)
    static let raw3200 = DJICameraISO(rawValue: 7)!
    /// `DJICameraISO6400` (8)
    static let raw6400 = DJICameraISO(rawValue: 8)!
}

extension DJICameraShutterSpeed {
    /// `DJICameraShutterSpeed1_1000` (16)
    static let raw1_1000 = DJICameraShutterSpeed(rawValue: 16)!
    /// `DJICameraShutterSpeed1_250` (25)
    static let raw1_250 = DJICameraShutterSpeed(rawValue: 25)!
    /// `DJICameraShutterSpeedAuto` (56)
    static let rawAuto = DJICameraShutterSpeed(rawValue: 56)!
}

extension DJICameraExposureCompensation {
    /// `DJICameraExposureCompensationN50` (0x01)
    static let rawN50 = DJICameraExposureCompensation(rawValue: 0x01)!
    /// `DJICameraExposureCompensationN33` (0x06)
    static let rawN33 = DJICameraExposureCompensation(rawValue: 0x06)!
    /// `DJICameraExposureCompensationN00` (0x10)
    static let rawN00 = DJICameraExposureCompensation(rawValue: 0x10)!
    /// `DJICameraExposureCompensationP13` (0x14)
    static let rawP13 = DJICameraExposureCompensation(rawValue: 0x14)!
    /// `DJICameraExposureCompensationP23` (0x17)
    static let rawP23 = DJICameraExposureCompensation(rawValue: 0x17)!
    /// `DJICameraExposureCompensationP30` (0x19)
    static let rawP30 = DJICameraExposureCompensation(rawValue: 0x19)!
    /// `DJICameraExposureCompensationP33` (0x1A)
    static let rawP33 = DJICameraExposureCompensation(rawValue: 0x1A)!
    /// `DJICameraExposureCompensationP50` (0x1F)
    static let rawP50 = DJICameraExposureCompensation(rawValue: 0x1F)!
}

extension DJICameraWhiteBalancePreset {
    /// `DJICameraWhiteBalancePresetAuto` (0x00)
    static let rawAuto = DJICameraWhiteBalancePreset(rawValue: 0x00)!
    /// `DJICameraWhiteBalancePresetSunny` (0x01)
    static let rawSunny = DJICameraWhiteBalancePreset(rawValue: 0x01)!
    /// `DJICameraWhiteBalancePresetCloudy` (0x02)
    static let rawCloudy = DJICameraWhiteBalancePreset(rawValue: 0x02)!
    /// `DJICameraWhiteBalancePresetCustom` (0x06)
    ///
    /// Das MSDK kennt keinen "Neutral"-Preset - die Liste endet bei
    /// `IndoorFluorescent` (0x05) und `Custom` (0x06).
    static let rawCustom = DJICameraWhiteBalancePreset(rawValue: 0x06)!
}

// MARK: - Gimbal

extension DJIGimbalMode {
    /// `DJIGimbalModeFree` (0)
    static let rawFree = DJIGimbalMode(rawValue: 0)!
    /// `DJIGimbalModeFPV` (1)
    static let rawFPV = DJIGimbalMode(rawValue: 1)!
    /// `DJIGimbalModeYawFollow` (2)
    static let rawYawFollow = DJIGimbalMode(rawValue: 2)!
}

extension DJIGimbalRotationMode {
    /// `DJIGimbalRotationModeRelativeAngle` (0)
    static let rawRelativeAngle = DJIGimbalRotationMode(rawValue: 0)!
    /// `DJIGimbalRotationModeAbsoluteAngle` (1)
    static let rawAbsoluteAngle = DJIGimbalRotationMode(rawValue: 1)!
}

// MARK: - ActiveTrack / QuickShot

extension DJIActiveTrackMode {
    /// `DJIActiveTrackModeTrace` (0)
    static let rawTrace = DJIActiveTrackMode(rawValue: 0)!
    /// `DJIActiveTrackModeQuickShot` (4)
    static let rawQuickShot = DJIActiveTrackMode(rawValue: 4)!
    /// `DJIActiveTrackModeCircle` (5)
    static let rawCircle = DJIActiveTrackMode(rawValue: 5)!
}

extension DJIActiveTrackQuickShotMode {
    /// `DJIActiveTrackQuickShotModeCircle` (0)
    static let rawCircle = DJIActiveTrackQuickShotMode(rawValue: 0)!
    /// `DJIActiveTrackQuickShotModeDronie` (1)
    static let rawDronie = DJIActiveTrackQuickShotMode(rawValue: 1)!
    /// `DJIActiveTrackQuickShotModeHelix` (2)
    static let rawHelix = DJIActiveTrackQuickShotMode(rawValue: 2)!
    /// `DJIActiveTrackQuickShotModeRocket` (3)
    static let rawRocket = DJIActiveTrackQuickShotMode(rawValue: 3)!
}

// MARK: - Virtual Sticks

extension DJIVirtualStickVerticalControlMode {
    /// `DJIVirtualStickVerticalControlModeVelocity` (0)
    static let rawVelocity = DJIVirtualStickVerticalControlMode(rawValue: 0)!
    /// `DJIVirtualStickVerticalControlModePosition` (1)
    static let rawPosition = DJIVirtualStickVerticalControlMode(rawValue: 1)!
}

extension DJIVirtualStickRollPitchControlMode {
    /// `DJIVirtualStickRollPitchControlModeAngle` (0)
    static let rawAngle = DJIVirtualStickRollPitchControlMode(rawValue: 0)!
    /// `DJIVirtualStickRollPitchControlModeVelocity` (1)
    static let rawVelocity = DJIVirtualStickRollPitchControlMode(rawValue: 1)!
}

extension DJIVirtualStickYawControlMode {
    /// `DJIVirtualStickYawControlModeAngle` (0)
    static let rawAngle = DJIVirtualStickYawControlMode(rawValue: 0)!
    /// `DJIVirtualStickYawControlModeAngularVelocity` (1)
    static let rawAngularVelocity = DJIVirtualStickYawControlMode(rawValue: 1)!
}

// MARK: - Video (DJIWidget)
//
// Die folgenden beiden Enums stammen aus DJIWidget, nicht aus dem MSDK. Sie
// sind ueber die Brueckenkopfdatei in Swift sichtbar. Ihre Fallnamen sind
// fuer den Swift-Importer nicht stabil vorhersagbar (`H264EncoderType_DJIMini2`
// wird je nach Kontext zu `._DJIMini2` oder `._djiMini2`), deshalb auch hier
// nur die Rohwerte.

extension H264EncoderType {
    /// `H264EncoderType_DJIMini2` (16)
    ///
    /// Die Mini 2 SE meldet sich beim Encoder als "DJI Mini 2" - es gibt
    /// keinen eigenen Eintrag fuer die SE.
    static let rawDJIMini2 = H264EncoderType(rawValue: 16)!
}

extension VideoStreamRotationType {
    /// `VideoStreamRotationDefault` (0)
    static let rawDefault = VideoStreamRotationType(rawValue: 0)!
}
