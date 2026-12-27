// The rules of a payment account, apart from the page (pay-account.test.ts). What may be saved is the server's to say.
export type Bank = { id: number; code: string; name: string };
/** A way to pay or be paid, as `fetch_top_up_methods` / `fetch_withdraw_methods` answer. */
export type Way = {
  payment_method_id: string; payment_method_identity: string; payment_method_checker: string;
  payment_method_network?: { identity: string; image?: string | null }[] | null; country_phone_code?: string | null; country_phone_digit?: number | null;
};
export type Wallet = { payment_wallet_id: string; payment_wallet_currency: string; payment_wallet_identity: string; payment_wallet_image?: string | null };

/** A Nigerian account number. */
export const NUBAN = 10;
const POPULAR = [/^opay/i, /^moniepoint/i, /^palmpay/i, /^kuda/i, /^access bank$/i, /^guaranty trust|^gtbank/i, /^zenith/i, /^first bank/i, /^united bank for africa|^uba$/i, /^wema/i];
/** The banks most people use (the list has over 700, in alphabetical order). */
export const popular = (banks: Bank[]) => POPULAR.map((re) => banks.find((b) => re.test(b.name))).filter((b): b is Bank => !!b);

const plain = (s: string) => s.toLowerCase().replace(/[^a-z0-9 ]/g, ' ').replace(/\s+/g, ' ').trim();
/** Short names people type for banks listed in full. */
const SHORT: Record<string, string> = { gtb: 'guaranty', gtbank: 'guaranty', gt: 'guaranty', uba: 'united bank for africa', fcmb: 'first city monument', fbn: 'first bank' };
/** Banks by name: those that start with what was typed come first. */
export function findBanks(banks: Bank[], typed: string, most = 40): Bank[] {
  const q = plain(typed);
  if (!q) return [];
  const long = SHORT[q], start: Bank[] = [], inside: Bank[] = [];
  for (const b of banks) {
    const n = plain(b.name);
    if (n.startsWith(q) || (long && n.startsWith(long))) start.push(b); else if (n.includes(q)) inside.push(b);
  }
  return [...start, ...inside].slice(0, most);
}
/** Ten places, filled as they are typed: "0123 4•• •••". */
export const places = (number: string, of = NUBAN) => number.slice(0, of).padEnd(of, '•').replace(/^(.{4})(.{3})(.*)$/, '$1 $2 $3').trim();
/** The question a name was found for. A name found for another bank or number is not this one's. */
export const holderKey = (bank: Bank | null, number: string) => (bank && number.length === NUBAN ? `${bank.code}|${number}` : '');
