import SwiftUI
import SongcarveCore

// MARK: - Visual sync compensation fader

/// Compact millisecond fader + numeric field + reset button. Positive values advance the visual cursor.
struct SyncFaderRow: View {
    @Binding var valueMs: Double
    var onReset: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Slider(value: $valueMs, in: -300...300, step: 1)
                .controlSize(.mini)
                .tint(abs(valueMs) > 0.01 ? Theme.cyan : Theme.brassBright)
                .frame(width: 96)
            TextField("0", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(abs(valueMs) > 0.01 ? Theme.cyan : Theme.text)
                .multilineTextAlignment(.trailing)
                .frame(width: 44, height: 24)
                .padding(.horizontal, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Theme.border, lineWidth: 1))
                .focused($focused)
                .onSubmit { commitText() }
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { commitText() }
                }
                .onChange(of: valueMs) { _, newValue in
                    if !focused { text = Self.format(newValue) }
                }
                .onAppear { text = Self.format(valueMs) }
            Text("ms")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textFaint)
                .fixedSize()
            Button {
                onReset()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(abs(valueMs) > 0.01 ? Theme.brassBright : Theme.textFaint)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Theme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(abs(valueMs) < 0.01)
            .opacity(abs(valueMs) < 0.01 ? 0.45 : 1)
            .help(T("Restablecer compensación a 0 ms"))
        }
    }

    private func commitText() {
        let normalized = text
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "+", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Double(normalized), value.isFinite {
            valueMs = max(-500, min(500, value.rounded()))
            text = Self.format(valueMs)
        } else {
            text = Self.format(valueMs)
        }
    }

    private static func format(_ value: Double) -> String {
        abs(value) < 0.5 ? "0" : String(format: "%+.0f", value)
    }
}

/// Transport-bar control for the selected song's sync compensation.
struct SyncOffsetControl: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine
    let song: Song

    private var offsetMs: Double { model.effectiveSyncOffsetMs(for: song) }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.left.and.right.circle.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(abs(offsetMs) > 0.01 ? Theme.cyan : Theme.textFaint)
            Text(T("Sincronía"))
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textDim)
                .fixedSize()
            SyncFaderRow(valueMs: Binding(get: { offsetMs }, set: { model.setSyncOffsetMs($0) }),
                         onReset: { model.resetSyncOffsetMs() })
        }
        .help(TF("Compensación visual de esta canción: %+.0f ms (positivo adelanta el cursor). Latencia de salida estimada: %.1f ms",
                 offsetMs, player.outputLatencySeconds * 1000))
    }
}

/// Global default sync compensation shown in Settings → General.
struct GlobalSyncOffsetCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: T("Sincronización audiovisual"))
            Text(T("Compensación visual por defecto para canciones sin ajuste propio. Un valor positivo adelanta el cursor para compensar latencias de salida; el modelo suma la latencia del procesador de tono, la salida del motor y el buffer/dispositivo de audio."))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(T("Desfase global"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.text.opacity(0.9))
                SyncFaderRow(valueMs: Binding(get: { model.globalSyncOffsetMs }, set: { model.setGlobalSyncOffsetMs($0) }),
                             onReset: { model.setGlobalSyncOffsetMs(0) })
                Spacer(minLength: 4)
                Text(TF("Latencia de salida: %.1f ms", model.player.outputLatencySeconds * 1000))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textFaint)
            }
        }
    }
}

// MARK: - Audio output device menu

struct AudioOutputMenu: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: PlayerEngine

    var body: some View {
        Menu {
            Button {
                model.useSystemDefaultOutputDevice()
            } label: {
                HStack {
                    Text(T("Salida predeterminada del sistema"))
                    if player.followsSystemDefault { Image(systemName: "checkmark") }
                }
            }
            Divider()
            ForEach(player.outputDevices) { device in
                Button {
                    model.selectOutputDevice(device)
                } label: {
                    HStack {
                        Text(device.name)
                        Spacer()
                        if !player.followsSystemDefault && device.id == player.outputDeviceID {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            if player.outputDevices.isEmpty {
                Text(T("No se encontraron dispositivos de salida"))
            }
            Divider()
            Button {
                player.refreshOutputDevices()
            } label: {
                Label(T("Actualizar dispositivos"), systemImage: "arrow.clockwise")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Theme.brassBright)
                Text(player.outputDeviceName.isEmpty ? T("Salida de audio") : player.outputDeviceName)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 105, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .heavy))
                    .opacity(0.6)
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.055)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.brass.opacity(0.3), lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(T("Seleccionar dispositivo de salida de audio (cambio en caliente sin detener la reproducción)"))
    }
}
