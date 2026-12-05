import SwiftUI
import AVFoundation

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    var onTap: (CGPoint) -> Void
    
    class VideoPreviewUIView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            return layer as! AVCaptureVideoPreviewLayer
        }
    }
    
    func makeUIView(context: Context) -> VideoPreviewUIView {
        let view = VideoPreviewUIView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        
        let tapGesture = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tapGesture)
        return view
    }
    
    func updateUIView(_ uiView: VideoPreviewUIView, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject {
        var parent: CameraPreviewView
        init(_ parent: CameraPreviewView) { self.parent = parent }
        
        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? VideoPreviewUIView else { return }
            let location = gesture.location(in: view)
            let devicePoint = view.videoPreviewLayer.captureDevicePointConverted(fromLayerPoint: location)
            parent.onTap(devicePoint)
        }
    }
}

enum ProControlTab: String, CaseIterable {
    case ev = "EV"
    case shutter = "快门"
    case iso = "ISO"
    case wb = "色温"
    case focus = "对焦"
}

struct ContentView: View {
    @StateObject private var camera = CameraManager()
    @State private var selectedProTab: ProControlTab = .ev
    @State private var shutterFlash: Bool = false
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                
                ZStack {
                    CameraPreviewView(session: camera.session) { devicePoint in
                        camera.focusAt(point: devicePoint)
                    }
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        Color.black.opacity(shutterFlash ? 0.7 : 0)
                            .animation(.easeOut(duration: 0.12), value: shutterFlash)
                    )
                    
                    VStack {
                        Spacer()
                        lensSelector
                            .padding(.bottom, 14)
                    }
                }
                
                Spacer()
                
                if camera.isProMode {
                    proControlPanel
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .padding(.bottom, 12)
                }
                
                Text("照片")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.04))
                    .padding(.bottom, 16)
                
                bottomShutterBar
                    .padding(.horizontal, 30)
                    .padding(.bottom, 24)
            }
        }
        .preferredColorScheme(.dark)
    }
    
    private var topBar: some View {
        HStack {
            HStack(spacing: 4) {
                Image(systemName: "hand.raised.slash.fill")
                    .font(.system(size: 11))
                Text("OIS 硬件防抖")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(.white.opacity(0.75))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.12))
            .clipShape(Capsule())
            
            Spacer()
            
            if camera.isProMode {
                Text("\(formatShutter(camera.shutterSpeedSeconds))  ISO \(Int(camera.iso))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.yellow)
            }
            
            Spacer()
            
            Button(action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    camera.isProMode.toggle()
                }
            }) {
                Text("PRO")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundColor(camera.isProMode ? .black : .white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(camera.isProMode ? Color(red: 1.0, green: 0.84, blue: 0.04) : Color.white.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
    }
    
    private var lensSelector: some View {
        HStack(spacing: 12) {
            ForEach(LensType.allCases) { lens in
                Button(action: {
                    let generator = UIImpactFeedbackGenerator(style: .light)
                    generator.impactOccurred()
                    camera.switchLens(to: lens)
                }) {
                    Text(lens.rawValue)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(camera.currentLens == lens ? Color(red: 1.0, green: 0.84, blue: 0.04) : .white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.55))
                        .clipShape(Circle())
                        .scaleEffect(camera.currentLens == lens ? 1.12 : 1.0)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.35))
        .clipShape(Capsule())
    }
    
    private var proControlPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 16) {
                ForEach(ProControlTab.allCases, id: \.self) { tab in
                    Button(action: { selectedProTab = tab }) {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(selectedProTab == tab ? Color(red: 1.0, green: 0.84, blue: 0.04) : .gray)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .background(selectedProTab == tab ? Color.white.opacity(0.12) : Color.clear)
                            .clipShape(Capsule())
                    }
                }
            }
            
            Group {
                switch selectedProTab {
                case .ev:
                    HStack {
                        Text("EV \(String(format: "%+.1f", camera.evBias))")
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 68, alignment: .leading)
                        Slider(value: $camera.evBias, in: camera.minEV...camera.maxEV, step: 0.1)
                            .accentColor(.yellow)
                            .onChange(of: camera.evBias) { _, _ in
                                camera.isAutoExposure = true
                                camera.applyManualExposure()
                            }
                        Button("重置") {
                            camera.evBias = 0.0
                            camera.isAutoExposure = true
                            camera.applyManualExposure()
                        }
                        .font(.system(size: 11))
                        .foregroundColor(.yellow)
                    }
                    
                case .shutter:
                    HStack {
                        Text(camera.isAutoExposure ? "AUTO" : formatShutter(camera.shutterSpeedSeconds))
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 68, alignment: .leading)
                        Slider(value: Binding(
                            get: { log2(camera.shutterSpeedSeconds) },
                            set: { newVal in
                                camera.isAutoExposure = false
                                camera.shutterSpeedSeconds = pow(2.0, newVal)
                                camera.applyManualExposure()
                            }
                        ), in: log2(camera.minShutterSeconds)...log2(camera.maxShutterSeconds))
                        .accentColor(.yellow)
                        
                        Button(camera.isAutoExposure ? "自动中" : "切自动") {
                            camera.isAutoExposure = true
                            camera.applyManualExposure()
                        }
                        .font(.system(size: 11))
                        .foregroundColor(.yellow)
                    }
                    
                case .iso:
                    HStack {
                        Text(camera.isAutoExposure ? "AUTO" : "ISO \(Int(camera.iso))")
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 68, alignment: .leading)
                        Slider(value: $camera.iso, in: camera.minISO...camera.maxISO, step: 10)
                            .accentColor(.yellow)
                            .onChange(of: camera.iso) { _, _ in
                                camera.isAutoExposure = false
                                camera.applyManualExposure()
                            }
                        Button(camera.isAutoExposure ? "自动中" : "切自动") {
                            camera.isAutoExposure = true
                            camera.applyManualExposure()
                        }
                        .font(.system(size: 11))
                        .foregroundColor(.yellow)
                    }
                    
                case .wb:
                    HStack {
                        Text(camera.isAutoWB ? "AUTO" : "\(Int(camera.temperature))K")
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 68, alignment: .leading)
                        Slider(value: $camera.temperature, in: 2500...8500, step: 100)
                            .accentColor(.yellow)
                            .onChange(of: camera.temperature) { _, _ in
                                camera.isAutoWB = false
                                camera.applyWhiteBalance()
                            }
                        Button(camera.isAutoWB ? "自动中" : "切自动") {
                            camera.isAutoWB = true
                            camera.applyWhiteBalance()
                        }
                        .font(.system(size: 11))
                        .foregroundColor(.yellow)
                    }
                    
                case .focus:
                    HStack {
                        Text(camera.isAutoFocus ? "AF" : String(format: "MF %.2f", camera.lensPosition))
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 68, alignment: .leading)
                        Slider(value: $camera.lensPosition, in: 0.0...1.0, step: 0.01)
                            .accentColor(.yellow)
                            .onChange(of: camera.lensPosition) { _, _ in
                                camera.isAutoFocus = false
                                camera.applyFocus()
                            }
                        Button(camera.isAutoFocus ? "自动中" : "切自动") {
                            camera.isAutoFocus = true
                            camera.applyFocus()
                        }
                        .font(.system(size: 11))
                        .foregroundColor(.yellow)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 14)
    }
    
    private var bottomShutterBar: some View {
        HStack {
            Group {
                if let image = camera.lastCapturedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.white.opacity(0.15)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            
            Spacer()
            
            Button(action: {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()
                shutterFlash = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    shutterFlash = false
                }
                camera.capturePhoto()
            }) {
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 74, height: 74)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 62, height: 62)
                }
            }
            
            Spacer()
            
            Color.clear
                .frame(width: 48, height: 48)
        }
    }
    
    private func formatShutter(_ seconds: Double) -> String {
        if seconds >= 1.0 {
            return String(format: "%.1fs", seconds)
        } else {
            let denominator = Int(round(1.0 / seconds))
            return "1/\(denominator)s"
        }
    }
}