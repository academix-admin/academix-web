import { supabaseBrowser } from '@/lib/supabase/client';

/**
 * A picture someone adds (_media_01): cut to the shape it will be shown in, made small, then uploaded once.
 * Drawing it again also drops everything hidden in the file, such as where the photo was taken.
 * The app's twin is `academix_utils/media/pictures.dart`.
 */
export type PictureProblem = 'pic_not_picture' | 'pic_too_big' | 'pic_too_small' | 'pic_failed';
export class PictureError extends Error { constructor(public problem: PictureProblem) { super(problem); } }

const MAX_FILE = 25 * 1024 * 1024;
const MIN_SIDE = 200;

/** Which part of the picture is kept: where (0 to 1 across what is left over, each way) and how close (1: as much as the shape allows). */
export type Crop = { x: number; y: number; zoom: number };
export const WHOLE: Crop = { x: 0.5, y: 0.5, zoom: 1 };
const inside = (n: number, least: number, most: number) => Math.min(most, Math.max(least, n));

/** The part of the picture in this shape that `crop` keeps. Never past an edge. */
export function cutFor(width: number, height: number, ratio: number, crop: Crop = WHOLE) {
  const wide = width / height > ratio, zoom = Math.max(1, crop.zoom);
  const w = (wide ? height * ratio : width) / zoom, h = (wide ? height : width / ratio) / zoom;
  return { x: (width - w) * inside(crop.x, 0, 1), y: (height - h) * inside(crop.y, 0, 1), w, h };
}
/** How close one may go: four times, but never so close that the part kept is too small to look sharp. */
export function closest(width: number, height: number, ratio: number) {
  const { w, h } = cutFor(width, height, ratio);
  return inside(Math.min(w, h) / MIN_SIDE, 1, 4);
}
/** Moved by a share of what is shown (dragging it across the whole frame is 1), or brought closer with the middle kept in place. */
export function moved(width: number, height: number, ratio: number, crop: Crop, by: { x?: number; y?: number; zoom?: number }): Crop {
  const zoom = inside(by.zoom ?? crop.zoom, 1, closest(width, height, ratio)), was = cutFor(width, height, ratio, crop), cut = cutFor(width, height, ratio, { ...crop, zoom });
  const at = (from: number, size: number, now: number, room: number, step = 0) => (room - now < 0.5 ? 0.5 : inside((from + size / 2 - now / 2 - step * now) / (room - now), 0, 1));
  return { zoom, x: at(was.x, was.w, cut.w, width, by.x), y: at(was.y, was.h, cut.h, height, by.y) };
}

export async function readPicture(file: File): Promise<ImageBitmap> {
  if (!file.type.startsWith('image/') && !/\.(jpe?g|png|webp|heic|avif)$/i.test(file.name)) throw new PictureError('pic_not_picture');
  if (file.size > MAX_FILE) throw new PictureError('pic_too_big');
  const picture = await createImageBitmap(file).catch(() => null);
  if (!picture) throw new PictureError('pic_not_picture');
  if (Math.min(picture.width, picture.height) < MIN_SIDE) { picture.close(); throw new PictureError('pic_too_small'); }
  return picture;
}

export async function shapePicture(picture: ImageBitmap, ratio: number, crop: Crop, width = 1200): Promise<Blob> {
  const cut = cutFor(picture.width, picture.height, ratio, crop);
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(Math.min(width, cut.w));
  canvas.height = Math.round(canvas.width / ratio);
  const pen = canvas.getContext('2d');
  if (!pen) throw new PictureError('pic_failed');
  pen.fillStyle = '#fff';   // a see-through picture gets paper behind it, not black
  pen.fillRect(0, 0, canvas.width, canvas.height);
  pen.drawImage(picture, cut.x, cut.y, cut.w, cut.h, 0, 0, canvas.width, canvas.height);
  const blob = await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', 0.84));
  if (!blob) throw new PictureError('pic_failed');
  return blob;
}

/** Puts it in the person's own folder and answers its address. It can never be changed after, so what was checked is what shows. */
export async function uploadPicture(usersId: string, blob: Blob): Promise<string> {
  const store = supabaseBrowser.storage.from('pictures');
  const { data, error } = await store.upload(`${usersId}/${crypto.randomUUID()}.jpg`, blob, { contentType: 'image/jpeg', cacheControl: '31536000' });
  if (error || !data) throw new PictureError('pic_failed');
  return store.getPublicUrl(data.path).data.publicUrl;
}
