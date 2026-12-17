//
//  PromptCoordinator.swift
//  Reynard
//
//  Created by Minh Ton on 16/6/26.
//

import GeckoView

@MainActor
protocol PromptPresenting {
    func present(_ request: PromptRequest, for session: GeckoSession) async -> PromptResponse?
    func update(_ request: PromptRequest)
    func dismiss(promptID: String)
}

@MainActor
final class PromptCoordinator: PromptDelegate {
    private let presenter: PromptPresenting
    private let onDialogWillPresent: ((GeckoSession) -> Void)?
    private let onPromptFinished: ((GeckoSession) -> Void)?
    
    init(
        presenter: PromptPresenting,
        onDialogWillPresent: ((GeckoSession) -> Void)? = nil,
        onPromptFinished: ((GeckoSession) -> Void)? = nil
    ) {
        self.presenter = presenter
        self.onDialogWillPresent = onDialogWillPresent
        self.onPromptFinished = onPromptFinished
    }
    
    func onPrompt(session: GeckoSession, request: PromptRequest) async -> PromptResponse? {
        if isDialog(request) {
            onDialogWillPresent?(session)
        }
        
        let response = await presenter.present(request, for: session)
        onPromptFinished?(session)
        return response
    }
    
    func onPromptUpdate(session: GeckoSession, request: PromptRequest) {
        presenter.update(request)
    }
    
    func onPromptDismiss(session: GeckoSession, promptId: String) {
        presenter.dismiss(promptID: promptId)
    }
    
    private func isDialog(_ request: PromptRequest) -> Bool {
        switch request {
        case .alert, .button, .text, .auth:
            return true
        case .beforeUnload, .folderUpload, .color, .dateTime, .file, .choice, .share:
            return false
        }
    }
}
