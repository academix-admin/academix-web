interface CurrencySymbolProps {
  size?: number;
  className?: string;
}

/**
 * The Academix coin (owner, 28 Dec 2026): gold on every background, light, green or dark, so an amount reads as coins at a glance.
 * Below 22px its rim is thinner and its letter larger, or both blur. The app draws the same two files (assets/svg/academix_coin*.svg).
 */
export default function CurrencySymbol({ size = 24, className }: CurrencySymbolProps) {
  const small = size < 22;
  return (
    <svg className={className} width={size} height={size} viewBox="0 0 48 48" aria-hidden="true" style={{ display: 'inline-block', flex: 'none', verticalAlign: '-0.14em', marginInlineEnd: Math.round(size * 0.2) }}>
      <circle cx="24" cy="25" r="23" fill="#b86e00" />
      <circle cx="24" cy="23" r="23" fill="#f0a500" />
      <circle cx="24" cy="23" r={small ? 20.5 : 19} fill="#ffcf40" />
      {!small && <path d="M6.2 28.5A19 19 0 0 1 33 6.3L13.4 38.8a19 19 0 0 1-7.2-10.3Z" fill="#ffe07a" />}
      <path transform={small ? 'translate(11.73 -3.36) scale(0.702)' : 'translate(13.08 -0.49) scale(0.627)'} fill="#6b3a00" d="M33.65 35.74V36.17C33.62 37.43 33.48 38.73 33.25 40.08C33.02 41.43 32.7 42.77 32.28 44.12C31.86 45.47 31.36 46.8 30.77 48.12C30.19 49.44 29.53 50.7 28.8 51.89C28.08 53.11 27.3 54.24 26.46 55.28C25.62 56.35 24.74 57.28 23.81 58.09L20.46 56.16C20.99 55.28 21.46 54.31 21.88 53.26C22.31 52.23 22.7 51.14 23.05 50.01C23.39 48.87 23.68 47.7 23.92 46.5C24.18 45.3 24.39 44.11 24.55 42.93C24.72 41.75 24.84 40.59 24.91 39.45C25 38.3 25.05 37.2 25.05 36.17C25.05 35.36 25.04 34.45 25.02 33.43C25.02 32.4 24.96 31.35 24.84 30.29C24.74 29.22 24.56 28.19 24.31 27.19C24.05 26.17 23.67 25.26 23.16 24.47C22.67 23.67 22.02 23.04 21.23 22.56C20.45 22.08 19.48 21.84 18.31 21.84C17.28 21.84 16.38 22.02 15.64 22.38C14.9 22.72 14.27 23.2 13.75 23.79C13.24 24.38 12.83 25.06 12.51 25.84C12.21 26.62 11.97 27.44 11.79 28.31C11.63 29.16 11.52 30.03 11.46 30.91C11.41 31.78 11.39 32.61 11.39 33.39V39.65H21.07V43.36H11.39V51.22H2.47V34.78C2.47 32.43 2.85 30.24 3.6 28.22C4.35 26.2 5.4 24.45 6.76 22.96C8.14 21.47 9.79 20.3 11.71 19.46C13.64 18.61 15.79 18.18 18.15 18.18C19.75 18.18 21.25 18.41 22.64 18.88C24.05 19.32 25.33 19.95 26.48 20.76C27.64 21.56 28.66 22.51 29.56 23.61C30.47 24.71 31.23 25.91 31.83 27.21C32.44 28.51 32.91 29.89 33.22 31.34C33.54 32.79 33.68 34.26 33.65 35.74Z" />
    </svg>
  );
}
