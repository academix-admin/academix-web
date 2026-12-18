import { describe, expect, it } from 'vitest';
import { checkPassword, classifyLogin, displayLogin, loginStatus } from './login-rules';

describe('classifyLogin', () => {
  it('tells email, phone and username apart, as the app does', () => {
    expect(classifyLogin('ada@example.com')).toEqual({
      kind: 'email',
      model: { loginType: 'UserLoginType.email', loginDetails: 'ada@example.com' },
    });
    expect(classifyLogin('2348000000000').model?.loginDetails).toBe('+2348000000000');
    expect(classifyLogin('ada_ok.1').model?.loginDetails).toBe('@ada_ok.1');
  });

  it('trims, and nothing typed is initial', () => {
    expect(classifyLogin('  ada@example.com ').kind).toBe('email');
    expect(classifyLogin('   ')).toEqual({ kind: 'initial', model: null });
  });

  it('anything else is an error with no model', () => {
    for (const bad of ['Ada', 'ada!', 'ada@', 'a b']) {
      expect(classifyLogin(bad)).toEqual({ kind: 'error', model: null });
    }
  });
});

describe('displayLogin', () => {
  it('shows a stored login without its @ or +', () => {
    expect(displayLogin({ loginType: 'UserLoginType.username', loginDetails: '@ada' })).toBe('ada');
    expect(displayLogin({ loginType: 'UserLoginType.phone', loginDetails: '+234' })).toBe('234');
    expect(displayLogin({ loginType: 'UserLoginType.email', loginDetails: 'a@b.co' })).toBe('a@b.co');
    expect(displayLogin(null)).toBe('');
  });

  it('round-trips with classifyLogin', () => {
    for (const typed of ['ada@example.com', '2348000000000', 'ada_ok']) {
      expect(displayLogin(classifyLogin(typed).model)).toBe(typed);
    }
  });
});

describe('checkPassword', () => {
  it('an existing 6-character password still signs in (never raise to 8 here)', () => {
    expect(checkPassword('Ab1!xy').valid).toBe(true);
  });

  it('needs upper, lower, number and a special character', () => {
    expect(checkPassword('ab1!xy').hasUppercase).toBe(false);
    expect(checkPassword('AB1!XY').hasLowercase).toBe(false);
    expect(checkPassword('Abc!xy').hasNumber).toBe(false);
    expect(checkPassword('Ab1cxy').hasSpecialChar).toBe(false);
    expect(checkPassword('Ab1!x').hasMinLength).toBe(false);
  });
});

it('loginStatus colours the field', () => {
  expect(loginStatus('error')).toBe('error');
  expect(loginStatus('initial')).toBe('default');
  expect(loginStatus('phone')).toBe('valid');
});
