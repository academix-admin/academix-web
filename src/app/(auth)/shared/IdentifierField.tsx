'use client';

import { useEffect, useState } from 'react';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import type { LoginModel } from '@/models/user-data';
import { classifyLogin, displayLogin, loginHelperKey, loginStatus, type LoginKind } from './login-identifier';

/**
 * The "email, phone or username" field, once, for login and forgot password (and the app's
 * login-identifier field). `useIdentifier` holds what was typed; the parsed login lives wherever the
 * page keeps it (a state-stack field), so coming back to the page restores it.
 */
export function useIdentifier(stored: LoginModel | null, store: (model: LoginModel | null) => void) {
  const [text, setText] = useState('');
  const [kind, setKind] = useState<LoginKind>('initial');

  // Restore from the stack. A stored login is always a valid kind; only typing can produce `error`,
  // and that is never stored.
  useEffect(() => {
    if (stored) {
      const shown = displayLogin(stored);
      const { kind: k } = classifyLogin(shown);
      setKind(k === 'error' ? 'initial' : k);
      setText(shown);
    } else {
      setKind('initial');
    }
  }, [stored]);

  const set = (raw: string) => {
    const typed = raw.trim();
    setText(typed);
    const { kind: k, model } = classifyLogin(typed);
    setKind(k);
    if (k === 'initial') store(null);
    else if (model) store(model);
  };

  const clear = () => setText('');

  return { text, kind, ready: kind !== 'initial' && kind !== 'error', set, clear };
}

export function IdentifierField({
  id,
  value,
  kind,
  onChange,
  label,
}: {
  id: string;
  value: string;
  kind: LoginKind;
  onChange: (value: string) => void;
  label?: string;
}) {
  const { t } = useLanguage();
  const status = loginStatus(kind);
  const helper = loginHelperKey(kind);
  return (
    <TextInput
      id={id}
      name={id}
      label={label ?? t('login_field_label')}
      hint={t('login_placeholder')}
      value={value}
      onChange={(_, e) => onChange(e.target.value)}
      required
      autoComplete="username"
      autoCapitalize="none"
      status={status}
      helperText={helper ? t(helper) : undefined}
      classNames={authFieldClasses(status)}
    />
  );
}
