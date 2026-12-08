import SwiftUI
import AVFoundation
import MediaPlayer

/// UIView backed by AVPlayerLayer. Registers itself for Picture in Picture when it is the visible surface.
struct PlayerLayerView: UIViewRepresentable {
    let controller: PlayerController
    var gravity: AVLayerVideoGravity = .resizeAspect

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        view.playerLayer.player = controller.player
        view.playerLayer.videoGravity = gravity
        controller.attachPictureInPicture(to: view.playerLayer)
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        view.playerLayer.videoGravity = gravity
        if view.playerLayer.player !== controller.player {
            view.playerLayer.player = controller.player
        }
    }
}

/// System volume through a hidden MPVolumeView slider — the only public-framework way to change it.
final class VolumeController {
    static let shared = VolumeController()
    let volumeView = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))

    private var slider: UISlider? {
        volumeView.subviews.compactMap { $0 as? UISlider }.first
    }

    var volume: Float {
        get { AVAudioSession.sharedInstance().outputVolume }
        set {
            let value = max(0, min(1, newValue))
            slider?.value = value
            slider?.sendActions(for: .valueChanged)
        }
    }
}

/// Puts the hidden volume view into the hierarchy (it must be on screen to work) and hides the system HUD.
struct HiddenVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = VolumeController.shared.volumeView
        view.alpha = 0.001
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
