/**
 * dialog-viewer's `layoutProp` in Academix's tokens (ACADEMIX_PLAN 5.4 shared pieces). Without it
 * the package draws its own defaults (a blue primary button), so every dialog spreads these first:
 *
 *   <dialog.DialogViewer layoutProp={{ ...dialogLayout, margin: '16px' }} ... />
 *
 * Danger buttons (`variant: 'danger'`) take `--danger-fill` (white on it reads in light and dark).
 *
 * CSS variables work here because the package writes these values into its styles. Light and dark
 * follow the tokens, so no `theme === 'light' ? … : …`.
 */
export const dialogButtons = {
  primaryColor: 'var(--accent-fill)',
  primaryTextColor: 'var(--on-accent)',
  secondaryColor: 'var(--sunken)',
  secondaryTextColor: 'var(--ink)',
  dangerColor: 'var(--danger-fill)',
  dangerTextColor: '#ffffff',
  buttonRadius: '12px',
  buttonFontWeight: 700,
} as const;

export const dialogLayout = {
  ...dialogButtons,
  backgroundColor: 'var(--bg)',
  titleColor: 'var(--ink)',
  messageColor: 'var(--muted)',
} as const;
