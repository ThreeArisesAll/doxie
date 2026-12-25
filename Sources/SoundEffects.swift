import AVFoundation
import Foundation

enum SoundOption: String, CaseIterable {
    case paw = "mutePaw"
    case bark = "muteBark"

    var title: String { self == .paw ? "拍击音效" : "犬吠音效" }
    var enabled: Bool {
        get { !UserDefaults.standard.bool(forKey: rawValue) }
        nonmutating set { UserDefaults.standard.set(!newValue, forKey: rawValue) }
    }
}

final class SoundEffects {
    private enum Clip: String, CaseIterable {
        case left = "PawLeft"
        case right = "PawRight"
        case woof = "Woof"
        case light = "WoofLight"

        var volume: Float {
            switch self {
            case .left, .right: return 0.56
            case .woof, .light: return 0.26
            }
        }
    }

    private let queue = DispatchQueue(label: "studio.biscuit.Doxie.sound", qos: .userInitiated)
    private var players = [Clip: AVAudioPlayer]()
    private var nextBark = Clip.woof

    init(_ resources: URL) {
        let folder = resources.appendingPathComponent("Sounds")
        queue.async {
            for clip in Clip.allCases {
                let url = folder.appendingPathComponent(clip.rawValue).appendingPathExtension("wav")
                do {
                    let player = try AVAudioPlayer(data: Data(contentsOf: url))
                    player.volume = clip.volume
                    self.players[clip] = player
                } catch {
                    NSLog("Doxie: 无法加载 %@", url.lastPathComponent)
                }
            }
        }
    }

    func preparePaw(left: Bool) {
        guard SoundOption.paw.enabled else { return }
        queue.async {
            guard let player = self.players[left ? .left : .right], !player.isPlaying else { return }
            player.prepareToPlay()
        }
    }

    func play(_ cue: ChaseCue) {
        let option: SoundOption = cue == .bark ? .bark : .paw
        guard option.enabled else { return }
        queue.async {
            let clip: Clip
            switch cue {
            case .tap(let left):
                clip = left ? .left : .right
            case .bark:
                clip = self.nextBark
                self.nextBark = clip == .woof ? .light : .woof
            }
            guard let player = self.players[clip] else { return }
            if player.isPlaying { player.stop() }
            player.currentTime = 0
            player.play()
        }
    }

    func stop() {
        queue.async {
            for player in self.players.values { player.stop() }
        }
    }
}
