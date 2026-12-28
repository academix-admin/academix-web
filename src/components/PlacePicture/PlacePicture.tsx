'use client';

import { useEffect, useState, useSyncExternalStore } from 'react';
import FeedScene from '@/components/FeedScene/FeedScene';
import { placePicture, type Place } from '@/lib/place-pictures';
import { deskBefore, deskNow, loadDesk, onDesk } from '@/lib/pictures/desk';

export function useDesk() {
  useEffect(loadDesk, []);
  return useSyncExternalStore(onDesk, deskNow, deskBefore);
}
/** One picture staff chose: a drawing by its code, or one they added. If that won't load, `children` stands in. */
export function ChosenPicture({ picture, live = true, children }: { picture: string; live?: boolean; children?: React.ReactNode }) {
  const [broken, setBroken] = useState<string | null>(null);
  if (!picture.startsWith('https:')) return <FeedScene scene={picture} live={live} still />;
  if (broken === picture) return <>{children}</>;
  // eslint-disable-next-line @next/next/no-img-element -- made small when it was added
  return <img src={picture} alt="" loading="lazy" decoding="async" onError={() => setBroken(picture)} style={{ objectFit: 'cover' }} />;
}
/** The picture of a place: its own drawing, unless staff chose another. */
export default function PlacePicture({ place, eager = false }: { place: Place; eager?: boolean }) {
  const chosen = useDesk().places[place];
  // eslint-disable-next-line @next/next/no-img-element -- our own drawing, 3 KB, nothing to resize
  const own = <img src={placePicture(place)} alt="" width={400} height={400} loading={eager ? undefined : 'lazy'} decoding="async" />;
  return chosen ? <ChosenPicture picture={chosen}>{own}</ChosenPicture> : own;
}
