import SwiftUI
import AppKit
import SongcarveCore

/// Shown when the 60-second free preview runs out or when playback is attempted after it is exhausted.
struct PaywallView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ArtDecoBackdrop().ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    RoundelEmblem(size: 78)
                    VStack(spacing: 6) {
                        Text(T("Vista previa agotada"))
                            .font(.decoDisplay(28))
                            .foregroundStyle(Theme.text)
                            .multilineTextAlignment(.center)
                        Text(TF("Has agotado tus %d segundos de vista previa gratuita.", AppConfig.previewSeconds))
                            .font(.decoBody(13, weight: .medium))
                            .foregroundStyle(Theme.brassBright)
                            .multilineTextAlignment(.center)
                        Text(T("Desbloquea la reproducción ilimitada con una licencia de pago único. Tu biblioteca y tus ajustes están intactos."))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.textDim)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        featureRow(icon: "play.circle.fill", text: T("Reproducción ilimitada de todas tus canciones"))
                        featureRow(icon: "key.fill", text: T("Licencia perpetua para esta versión mayor · hasta 2 Macs"))
                        featureRow(icon: "creditcard.fill", text: T("Pago único · sin suscripciones ni cuentas"))
                        featureRow(icon: "lock.open.fill", text: T("Puedes desactivar este Mac cuando quieras desde Ajustes → Licencia"))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.035)))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.brass.opacity(0.25), lineWidth: 1))

                    VStack(spacing: 10) {
                        Button {
                            if let url = URL(string: AppConfig.purchaseURL) { NSWorkspace.shared.open(url) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "creditcard.fill")
                                Text(T("Comprar licencia"))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButtonStyle(height: 42, corner: 11))

                        Button {
                            openLicenseSettings()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "key.fill")
                                Text(T("Ya tengo una clave"))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 40, corner: 11))
                    }

                    Text(TF("Se abrirá %@ en tu navegador para completar la compra con Polar. La activación de la clave requiere conexión a Internet.", AppConfig.website))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.textFaint)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Button(T("Seguir explorando")) { dismiss() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.cyan)

                    Text(TF("¿Dudas con tu licencia? Escribe a %@.", AppConfig.supportEmail))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.textFaint)
                        .multilineTextAlignment(.center)
                }
                .padding(30)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(width: 580, height: 640)
        .preferredColorScheme(.dark)
    }

    private func featureRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.brassBright)
                .frame(width: 18)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func openLicenseSettings() {
        model.requestSettingsTab(.license)
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            openSettings()
        }
    }
}
