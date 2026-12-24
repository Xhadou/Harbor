import AVFAudio
import MediaPlayer
import SwiftUI

/// The phone's own volume, the one its buttons set. Only the system's slider may change it, so one stands
/// unseen behind the player's.
@MainActor
@Observable
final class PhoneVolume {
    private(set) var level = 1.0
    @ObservationIgnored fileprivate let view = MPVolumeView(frame: CGRect(x: -400, y: -400, width: 200, height: 40))
    @ObservationIgnored private var watch: NSKeyValueObservation?
    @ObservationIgnored private var before = 0.5
    private var slider: UISlider? { view.subviews.lazy.compactMap { $0 as? UISlider }.first }

    init() {
        level = Double(AVAudioSession.sharedInstance().outputVolume)
        watch = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, c in
            let to = Double(c.newValue ?? 1)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.level = to } }
        }
    }

    func set(_ to: Double) {
        level = min(max(to, 0), 1)
        slider?.setValue(Float(level), animated: false)
        slider?.sendActions(for: .valueChanged)
    }

    func mute() { if level > 0 { before = level; set(0) } else { set(max(before, 0.1)) } }
}

/// While it is in a page the system shows no volume of its own over the film.
struct VolumeAnchor: UIViewRepresentable {
    let volume: PhoneVolume
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false
        v.isAccessibilityElement = false
        v.accessibilityElementsHidden = true
        v.addSubview(volume.view)
        // Its AirPlay button would be read out though nobody can see it.
        volume.view.subviews.filter { $0 is UIButton }.forEach { $0.alpha = 0 }
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {}
}
