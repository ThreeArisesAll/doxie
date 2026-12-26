import AVFoundation
import Foundation

enum SoundOption: String, CaseIterable {
    case paw = "mutePaw"
    case bark = "muteBark"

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
        case crash = "Crash"

        var key: String {
            switch self {
            case .left: return "tap_left"
            case .right: return "tap_right"
            case .woof: return "sprint"
            case .light: return "sprint_alt"
            case .crash: return "crash"
            }
        }

        var volume: Float {
            switch self {
            case .left, .right: return 0.56
            case .woof, .light, .crash: return 0.26
            }
        }
    }

    private let resources: URL
    private let queue = DispatchQueue(label: "studio.biscuit.Doxie.sound", qos: .userInitiated)
    private var players = [Clip: AVAudioPlayer]()
    private var nextBark = Clip.woof

    init(_ resources: URL) {
        self.resources = resources
        loadCharacter(nil)
    }

    func loadCharacter(_ pack: CharacterPack?) {
        queue.async {
            for p in self.players.values { p.stop() }
            self.players.removeAll()
            let defaultFolder = self.resources.appendingPathComponent("Sounds")
            let isBiscuit = pack == nil || pack?.id == "biscuit"
            for clip in Clip.allCases {
                let url: URL?
                if let pack, let rel = pack.sounds?[clip.key] {
                    url = pack.root.appendingPathComponent(rel)
                } else if isBiscuit && clip != .crash {
                    url = defaultFolder.appendingPathComponent(clip.rawValue).appendingPathExtension("wav")
                } else {
                    url = nil
                }
                guard let url, FileManager.default.fileExists(atPath: url.path) else { continue }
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
        let option: SoundOption = {
            switch cue {
            case .tap: return .paw
            case .bark, .crash: return .bark
            }
        }()
        guard option.enabled else { return }
        queue.async {
            let clip: Clip
            switch cue {
            case .tap(let left):
                clip = left ? .left : .right
            case .bark:
                clip = self.nextBark
                self.nextBark = clip == .woof ? .light : .woof
            case .crash:
                clip = .crash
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
