import CarPlay
import UIKit

/// Atlas v CarPlay: ťukneš na ikonu, Atlas začne poslouchat a jede, dokud neřekneš "konec jízdy".
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var voiceTemplate: CPVoiceControlTemplate?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        let talk = CPListItem(text: "Mluvit s Atlasem", detailText: "Poslouchá, dokud neřekneš „konec jízdy“")
        talk.handler = { [weak self] _, completion in
            self?.startVoice()
            completion()
        }
        let stop = CPListItem(text: "Přestat poslouchat", detailText: nil)
        stop.handler = { [weak self] _, completion in
            Task { @MainActor in AtlasEngine.shared.stopContinuous() }
            self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
            completion()
        }
        let list = CPListTemplate(title: "Atlas", sections: [CPListSection(items: [talk, stop])])
        interfaceController.setRootTemplate(list, animated: false, completion: nil)
        startVoice()
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController) {
        Task { @MainActor in AtlasEngine.shared.stopContinuous() }
        self.interfaceController = nil
        voiceTemplate = nil
    }

    private func startVoice() {
        let image = UIImage(systemName: "waveform")
        let states = [
            CPVoiceControlState(identifier: "listening", titleVariants: ["Poslouchám", "Atlas poslouchá"], image: image, repeats: true),
            CPVoiceControlState(identifier: "thinking", titleVariants: ["Přemýšlím"], image: UIImage(systemName: "ellipsis"), repeats: true),
            CPVoiceControlState(identifier: "speaking", titleVariants: ["Mluvím"], image: UIImage(systemName: "speaker.wave.2"), repeats: true),
        ]
        let template = CPVoiceControlTemplate(voiceControlStates: states)
        voiceTemplate = template
        interfaceController?.presentTemplate(template, animated: true, completion: nil)
        Task { @MainActor in
            let engine = AtlasEngine.shared
            engine.onPhase = { [weak self] phase in
                let id: String
                switch phase {
                case .thinking: id = "thinking"
                case .speaking: id = "speaking"
                default: id = "listening"
                }
                self?.voiceTemplate?.activateVoiceControlState(withIdentifier: id)
                if phase == .off {
                    self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
                }
            }
            if !engine.continuous { engine.startContinuous() }
        }
    }
}
