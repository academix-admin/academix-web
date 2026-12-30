import type { Metadata, Viewport } from 'next';
import './globals.css';
import { ThemeProvider } from '@/context/ThemeContext';
import { LanguageProvider } from '@/context/LanguageContext';
import { Almarai } from 'next/font/google'
import { AuthProvider } from '@/providers/AuthProvider'
import { ViewportInsetsProvider } from '@academix-admin/navigation-stack'
import { AppLock } from '@/components/AppLock'
import GuardianGate from '@/components/GuardianGate/GuardianGate'
import { getSiteUrl } from '@/lib/site-url';
import { EARLY_TAP } from '@/lib/early-tap';
import { FIRST_PAINT } from '@/lib/first-paint';
import ErrorWatcher from '@/components/ErrorWatcher';
import CameFrom from '@/components/CameFrom';
import AppToasts from '@/providers/AppToasts'
import NavDevtools from '@/components/NavDevtools';

// The app's font (academix-app sets Almarai through google_fonts), so a screen reads the same on
// both platforms (ACADEMIX_PLAN Part VIII 5.4). next/font self-hosts it at build time.
const almarai = Almarai({
  subsets: ['latin'],
  weight: ['300', '400', '700', '800'],
  variable: '--font-almarai',
  display: 'swap',
})

export const metadata: Metadata = {
  metadataBase: new URL(getSiteUrl()),
  applicationName: 'Academix',
  appleWebApp: { capable: true, title: 'Academix' },
  title: { default: 'Academix: live quizzes on what you know', template: '%s | Academix' },
  description: 'Play live quizzes against real people, practise free, and make quizzes your friends can answer.',
};

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
  themeColor: [{ media: '(prefers-color-scheme: light)', color: '#ffffff' }, { media: '(prefers-color-scheme: dark)', color: '#121212' }],
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    // The script below adds the theme class before React arrives.
    <html lang="en" className={almarai.variable} suppressHydrationWarning>
      <body suppressHydrationWarning>
        <script dangerouslySetInnerHTML={{ __html: `${FIRST_PAINT};${EARLY_TAP}` }} />
        <ErrorWatcher />
        <CameFrom />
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
                  <NavDevtools />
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
