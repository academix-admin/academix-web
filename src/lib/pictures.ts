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

/** The largest part of the picture in this shape, kept around `focus` (0 to 1 on the side that is cut). */
export function cutFor(width: number, height: number, ratio: number, focus = 0.5) {
  const wide = width / height > ratio;
  const w = wide ? height * ratio : width, h = wide ? height : width / ratio;
  const f = Math.min(1, Math.max(0, focus));
  return { x: (width - w) * (wide ? f : 0.5), y: (height - h) * (wide ? 0.5 : f), w, h };
}

export async function readPicture(file: File): Promise<ImageBitmap> {
  if (!file.type.startsWith('image/') && !/\.(jpe?g|png|webp|heic|avif)$/i.test(file.name)) throw new PictureError('pic_not_picture');
  if (file.size > MAX_FILE) throw new PictureError('pic_too_big');
  const picture = await createImageBitmap(file).catch(() => null);
  if (!picture) throw new PictureError('pic_not_picture');
  if (Math.min(picture.width, picture.height) < MIN_SIDE) { picture.close(); throw new PictureError('pic_too_small'); }
  return picture;
}

export async function shapePicture(picture: ImageBitmap, ratio: number, focus: number, width = 1200): Promise<Blob> {
  const cut = cutFor(picture.width, picture.height, ratio, focus);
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
