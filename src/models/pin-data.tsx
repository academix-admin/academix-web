export interface PinData  {
    inUse: boolean;
    /** What the PIN is for, in one line: "Pay ₦5,107.50". */
    what?: string;
    action: (pin: string) => Promise<void>;
}