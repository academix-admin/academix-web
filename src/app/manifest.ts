import type { MetadataRoute } from 'next';

/** Lets Academix be added to a home screen (on iPhone that is also what allows its notifications). */
export default function manifest(): MetadataRoute.Manifest {
  return {
    name: 'Academix', short_name: 'Academix', description: 'Quizzes you play live, for coins.', id: '/main', start_url: '/main', scope: '/',
    display: 'standalone', background_color: '#ffffff', theme_color: '#ffffff',
    icons: [
      { src: '/icon-192.png', sizes: '192x192', type: 'image/png' },
      { src: '/icon-512.png', sizes: '512x512', type: 'image/png' },
      { src: '/icon-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
    ],
  };
}
