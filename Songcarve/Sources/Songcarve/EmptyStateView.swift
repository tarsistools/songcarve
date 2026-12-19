import SwiftUI
import SongcarveCore

struct EmptyStateView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 24)
            hero
            VStack(spacing: 12) {
                Text(T("Convierte cualquier canción\nen acordes"))
                    .font(.decoDisplay(42))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.text)
                    .lineSpacing(2)
                Text(T("Arrastra tus archivos, busca una canción por su nombre o conecta tu cuenta de Suno (opcional y experimental). Songcarve detecta acordes, tempo y tonalidad en tu Mac. Prueba gratis 60 s y desbloquea la reproducción ilimitada con un pago único."))
                    .font(.system(size: 14.5))
                    .foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .frame(maxWidth: 580)
            }
            HStack(spacing: 10) {
                Button {
                    model.showFileImporter = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text(T("Elegir archivos…"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(height: 46, corner: 14))

                Button {
                    model.openSearchSheet()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                        Text(T("Buscar canciones"))
                    }
                }
                .buttonStyle(SecondaryButtonStyle(height: 46, corner: 14))

                Button {
                    model.openLinkSheet()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                        Text(T("Añadir desde enlace"))
                    }
                }
                .buttonStyle(SecondaryButtonStyle(height: 46, corner: 14))

                Button {
                    model.openSunoSheet()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(Color(hex: 0xFDE68A))
                        Text(T("Suno"))
                    }
                }
                .buttonStyle(SecondaryButtonStyle(height: 46, corner: 14))
            }
            features
            Text(T("MP3 · M4A · AAC · WAV · FLAC · AIFF · MP4      Enlaces: YouTube, SoundCloud, Bandcamp…"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .multilineTextAlignment(.center)
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hero: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Theme.brass.opacity(0.30), Color.clear], center: .center, startRadius: 5, endRadius: 130))
                .frame(width: 260, height: 260)
            Circle()
                .stroke(Theme.brass.opacity(0.35), lineWidth: 1)
                .frame(width: 178, height: 178)
            Circle()
                .stroke(Theme.brass.opacity(0.18), lineWidth: 0.8)
                .frame(width: 206, height: 206)
            RoundelEmblem(size: 138)
                .shadow(color: Color.black.opacity(0.5), radius: 22, x: 0, y: 12)
            floatingNote(icon: "music.note", x: -132, y: -52, color: Theme.brassBright, size: 20, delay: 0.0)
            floatingNote(icon: "music.quarternote.3", x: 136, y: -30, color: Theme.pink, size: 21, delay: 0.6)
            floatingNote(icon: "music.note", x: 122, y: 62, color: Theme.amber, size: 16, delay: 1.1)
            floatingNote(icon: "music.note.list", x: -138, y: 46, color: Theme.cyan, size: 17, delay: 0.3)
        }
        .frame(width: 320, height: 230)
    }

    private func floatingNote(icon: String, x: CGFloat, y: CGFloat, color: Color, size: CGFloat, delay: Double) -> some View {
        FloatingNote(icon: icon, color: color, size: size, delay: delay)
            .offset(x: x, y: y)
    }

    private var features: some View {
        HStack(spacing: 10) {
            featureCard(icon: "infinity", title: T("Sin límites"), subtitle: T("Canciones ilimitadas"))
            featureCard(icon: "lock.shield.fill", title: T("100 % local"), subtitle: T("Tu audio no sale de tu Mac"))
            featureCard(icon: "guitars.fill", title: T("4 instrumentos"), subtitle: T("Guitarra, ukelele, piano, mandolina"))
            featureCard(icon: "square.and.arrow.up", title: T("PDF y MIDI"), subtitle: T("Exporta lo que necesites"))
        }
        .padding(.top, 6)
    }

    private func featureCard(icon: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.violet)
            Text(title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
            Text(subtitle)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.textDim)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 128, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
    }
}

struct FloatingNote: View {
    let icon: String
    let color: Color
    let size: CGFloat
    let delay: Double
    @State private var up = false

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(color)
            .padding(10)
            .background(Circle().fill(Theme.panelHi.opacity(0.9)))
            .overlay(Circle().stroke(color.opacity(0.35), lineWidth: 1))
            .offset(y: up ? -7 : 6)
            .animation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true).delay(delay), value: up)
            .onAppear { up = true }
    }
}
