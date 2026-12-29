'use client';

import { useRef, type ComponentProps } from 'react';
import CustomScrollDatePicker from '@academix-admin/scroll-date-picker';

/**
 * The date wheel, as Academix uses it. The kit's wheel says a date as it opens, before anyone has touched it, so opening it filled in an
 * answer nobody gave (a birthday exactly 18 years ago; a statement starting today). Here only a date the person turned to counts.
 */
export default function DateWheel({ onChange, ...wheel }: ComponentProps<typeof CustomScrollDatePicker>) {
  const turned = useRef(false), mark = () => { turned.current = true; };
  return (
    <div onPointerDownCapture={mark} onTouchStartCapture={mark} onWheelCapture={mark} onKeyDownCapture={mark} onClickCapture={mark}>
      <CustomScrollDatePicker {...wheel} onChange={(d) => { if (turned.current) onChange?.(d); }} />
    </div>
  );
}
