import SwiftUI
import AppKit
import SongcarveCore

struct AddByLinkView: View {
    @EnvironmentObject var model: AppModel
    @State private var text: String = ""
    @FocusState private var focused: Bool

    private var isWorking: Bool {
        if case .working = model.linkJob?.phase { return true }
        return false
    }

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            header
            inputRow
            HStack(spacing: 5) {
                Text(T("¿No tienes el enlace?"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                Button(T("Búscala por nombre")) {
                    model.switchFromLinkToSearch()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Theme.cyan)
                Spacer(minLength: 0)
            }
            toolInfo
            if let job = model.linkJob {
                jobView(job)
            }
            HStack(spacing: 8) {
                Spacer()
                Button(T("Cerrar")) {
                    if case .failed = model.linkJob?.phase { model.linkJob = nil }
                    model.showLinkSheet = false
                }
                .buttonStyle(SecondaryButtonStyle(height: 38, corner: 11))
                .keyboardShortcut(.cancelAction)

                Button {
                    start()
                } label: {
                    HStack(spacing: 7) {
                        if isWorking {
                            ProgressView().controlSize(.small).scaleEffect(0.75)
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                        }
                        Text(isWorking ? T("Importando…") : T("Importar canción"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(height: 38, corner: 11))
                .disabled(trimmed.isEmpty || isWorking)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 570)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
        .onAppear {
            text = model.linkPrefill
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 44, height: 44)
                Image(systemName: "link")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(T("Añadir desde un enlace"))
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(T("YouTube, SoundCloud, Bandcamp… o un enlace directo a un archivo de audio"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textDim)
            }
            Spacer(minLength: 0)
        }
    }

    private var inputRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "globe")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textFaint)
                TextField(T("https://…"), text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.text)
                    .focused($focused)
                    .disabled(isWorking)
                    .onSubmit { if !trimmed.isEmpty && !isWorking { start() } }
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.panelHi.opacity(0.75)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.borderHi, lineWidth: 1))

            Button(T("Pegar")) {
                if let s = NSPasteboard.general.string(forType: .string) {
                    text = s.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            .buttonStyle(SecondaryButtonStyle(height: 42, corner: 11))
            .disabled(isWorking)
            .help(T("Pegar el contenido del portapapeles"))
        }
    }

    private var toolInfo: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: model.ytDlpAvailable ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(model.ytDlpAvailable ? Theme.green : Theme.amber)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                if model.ytDlpAvailable {
                    Text(T("yt-dlp detectado: los enlaces de vídeo y música se convierten en audio automáticamente."))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(T("yt-dlp no está instalado. Puedes importar enlaces directos a archivos de audio (MP3, M4A, WAV…). Para YouTube, SoundCloud y más, instálalo con Homebrew:"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Text(T("brew install yt-dlp"))
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.35)))
                        Button(T("Copiar")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("brew install yt-dlp", forType: .string)
                            model.showToast(T("Comando copiado"))
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.cyan)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }

    @ViewBuilder private func jobView(_ job: LinkImportJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch job.phase {
            case .working:
                HStack(spacing: 8) {
                    Text(job.stage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text("\(Int((job.progress * 100).rounded()))%")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.cyan)
                        .monospacedDigit()
                }
                ProgressView(value: max(0.02, min(1, job.progress)))
                    .progressViewStyle(.linear)
                    .tint(Theme.violet)
            case .failed(let message):
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.red)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(T("No se pudo importar"))
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(Theme.text)
                        Text(message)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.text.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.red.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.red.opacity(0.3), lineWidth: 1))
            }
        }
    }

    private func start() {
        guard !trimmed.isEmpty, !isWorking else { return }
        model.startLinkImport(trimmed)
        focused = false
    }
}
