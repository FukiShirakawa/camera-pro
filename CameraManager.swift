import AVFoundation
import SwiftUI
import Photos
import Combine

enum LensType: String, CaseIterable, Identifiable {
    case ultraWide = "0.5"
    case wide = "1x"
    case telephoto = "5x"
    
    var id: String { self.rawValue }
    
    var deviceType: AVCaptureDevice.DeviceType {
        switch self {
        case .ultraWide: return .builtInUltraWideCamera
        case .wide: return .builtInWideAngleCamera
        case .telephoto: return .builtInTelephotoCamera
        }
    }
}

class CameraManager: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    @Published var session = AVCaptureSession()
    @Published var currentLens: LensType = .wide
    @Published var isProMode: Bool = false
    @Published var lastCapturedImage: UIImage?
    
    @Published var isAutoExposure: Bool = true
    @Published var iso: Float = 100
    @Published var minISO: Float = 32
    @Published var maxISO: Float = 3200
    
    @Published var shutterSpeedSeconds: Double = 1.0 / 60.0
    @Published var minShutterSeconds: Double = 1.0 / 8000.0
    @Published var maxShutterSeconds: Double = 1.0
    
    @Published var evBias: Float = 0.0
    @Published var minEV: Float = -3.0
    @Published var maxEV: Float = 3.0
    
    @Published var isAutoWB: Bool = true
    @Published var temperature: Float = 5200
    
    @Published var isAutoFocus: Bool = true
    @Published var lensPosition: Float = 0.5
    
    private var currentDevice: AVCaptureDevice?
    private var photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.procamera.sessionQueue")
    
    override init() {
        super.init()
        checkPermissionsAndSetup()
    }
    
    private func checkPermissionsAndSetup() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted { self.setupSession() }
            }
        default:
            break
        }
    }
    
    private func setupSession() {
        sessionQueue.async {
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            
            self.configureCameraInput(for: .wide)
            
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
                if #available(iOS 17.0, *) {
                    self.photoOutput.maxPhotoQualityPrioritization = .quality
                }
            }
            
            self.session.commitConfiguration()
            self.session.startRunning()
        }
    }
    
    func switchLens(to lens: LensType) {
        guard lens != currentLens else { return }
        sessionQueue.async {
            self.session.beginConfiguration()
            self.configureCameraInput(for: lens)
            self.session.commitConfiguration()
            DispatchQueue.main.async {
                self.currentLens = lens
            }
        }
    }
    
    private func configureCameraInput(for lens: LensType) {
        for input in session.inputs {
            session.removeInput(input)
        }
        
        guard let device = AVCaptureDevice.default(lens.deviceType, for: .video, position: .back) else {
            return
        }
        
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
                self.currentDevice = device
                updateDeviceCapabilities(device: device)
            }
        } catch {
            print("镜头配置失败: \(error.localizedDescription)")
        }
    }
    
    private func updateDeviceCapabilities(device: AVCaptureDevice) {
        DispatchQueue.main.async {
            self.minISO = device.activeFormat.minISO
            self.maxISO = min(device.activeFormat.maxISO, 6400)
            self.iso = max(self.minISO, min(100, self.maxISO))
            
            self.minShutterSeconds = max(CMTimeGetSeconds(device.activeFormat.minExposureDuration), 1.0 / 8000.0)
            self.maxShutterSeconds = min(CMTimeGetSeconds(device.activeFormat.maxExposureDuration), 1.0)
            
            self.minEV = device.minExposureTargetBias
            self.maxEV = device.maxExposureTargetBias
            self.evBias = 0.0
            
            self.isAutoExposure = true
            self.isAutoWB = true
            self.isAutoFocus = true
        }
    }
    
    func applyManualExposure() {
        guard let device = currentDevice else { return }
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if self.isAutoExposure {
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                    device.setExposureTargetBias(self.evBias, completionHandler: nil)
                } else {
                    if device.isExposureModeSupported(.custom) {
                        let clampedISO = max(device.activeFormat.minISO, min(self.iso, device.activeFormat.maxISO))
                        let duration = CMTimeMakeWithSeconds(self.shutterSpeedSeconds, preferredTimescale: 1_000_000_000)
                        device.setExposureModeCustom(duration: duration, iso: clampedISO, completionHandler: nil)
                    }
                }
                device.unlockForConfiguration()
            } catch {
                print("曝光调整失败: \(error)")
            }
        }
    }
    
    func applyWhiteBalance() {
        guard let device = currentDevice else { return }
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if self.isAutoWB {
                    if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                        device.whiteBalanceMode = .continuousAutoWhiteBalance
                    }
                } else {
                    let tempAndTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                        temperature: self.temperature,
                        tint: 0
                    )
                    var gains = device.deviceWhiteBalanceGains(for: tempAndTint)
                    let maxGain = device.maxWhiteBalanceGain
                    gains.redGain = max(1.0, min(gains.redGain, maxGain))
                    gains.greenGain = max(1.0, min(gains.greenGain, maxGain))
                    gains.blueGain = max(1.0, min(gains.blueGain, maxGain))
                    
                    device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                }
                device.unlockForConfiguration()
            } catch {
                print("白平衡调整失败: \(error)")
            }
        }
    }
    
    func applyFocus() {
        guard let device = currentDevice else { return }
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if self.isAutoFocus {
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                } else {
                    if device.isFocusModeSupported(.locked) {
                        device.setFocusModeLocked(lensPosition: self.lensPosition, completionHandler: nil)
                    }
                }
                device.unlockForConfiguration()
            } catch {
                print("对焦调整失败: \(error)")
            }
        }
    }
    
    func focusAt(point: CGPoint) {
        guard let device = currentDevice else { return }
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = point
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.autoExpose) && self.isAutoExposure {
                    device.exposurePointOfInterest = point
                    device.exposureMode = .autoExpose
                }
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.isAutoFocus = true
                }
            } catch {
                print("定点对焦失败: \(error)")
            }
        }
    }
    
    func capturePhoto() {
        sessionQueue.async {
            let settings = AVCapturePhotoSettings()
            if #available(iOS 16.0, *) {
                settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            }
            settings.photoQualityPrioritization = .quality
            
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }
    
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let imageData = photo.fileDataRepresentation(),
              let image = UIImage(data: imageData) else { return }
        
        DispatchQueue.main.async {
            self.lastCapturedImage = image
        }
        
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            if status == .authorized || status == .limited {
                PHPhotoLibrary.shared().performChanges({
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: imageData, options: nil)
                })
            }
        }
    }
}