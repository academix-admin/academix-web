import type { Metadata, Viewport } from 'next';
import './globals.css';
import { ThemeProvider } from '@/context/ThemeContext';
import { LanguageProvider } from '@/context/LanguageContext';
import { Almarai } from 'next/font/google'
import { AuthProvider } from '@/providers/AuthProvider'
import { ViewportInsetsProvider } from '@academix-admin/navigation-stack'
import { AppLock } from '@/components/AppLock'
import GuardianGate from '@/components/GuardianGate/GuardianGate'
import ErrorWatcher from '@/components/ErrorWatcher';
import AppToasts from '@/providers/AppToasts'
import { NavigationDevtools } from "@academix-admin/navigation-stack/devtools";

// The app's font (academix-app sets Almarai through google_fonts), so a screen reads the same on
// both platforms (ACADEMIX_PLAN Part VIII 5.4). next/font self-hosts it at build time.
const almarai = Almarai({
  subsets: ['latin'],
  weight: ['300', '400', '700', '800'],
  variable: '--font-almarai',
  display: 'swap',
})

export const metadata: Metadata = {
  title: 'Academix',
  description: 'Gamified educational quiz platform.',
};

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
  maximumScale: 1,
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={almarai.variable}>
      <body>
        <ErrorWatcher />
        <ThemeProvider>
          <LanguageProvider>
            <AppToasts>
            <AuthProvider>
              <AppLock>
              <GuardianGate>
                {/* revealFocusedField: the field being typed in is scrolled clear of the keyboard by its
                    own scroller (the auth body, a page), as on a native screen. */}
                <ViewportInsetsProvider revealFocusedField>
                  {children}
                  {/*
                    Navigation devtools. Renders null in production builds (the dev branch is
                    stripped at build time via process.env.NODE_ENV), so this is safe to leave
                    mounted permanently rather than guarding it here. Alt+N toggles the panel.
                    Playwright forces it on against prod builds via window.__NAV_STACK_DEVTOOLS__.
                  */}
                  <NavigationDevtools />
                </ViewportInsetsProvider>
              </GuardianGate>
              </AppLock>
            </AuthProvider>
            </AppToasts>
          </LanguageProvider>
        </ThemeProvider>
      </body>
    </html>
  );
}
