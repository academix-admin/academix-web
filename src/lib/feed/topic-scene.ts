/**
 * The drawn picture that suits a topic by its name ("Champions League" is football), so a topic without its own image never shows
 * bare initials, and two topics of one family don't look the same. The rules and the drawings are in src/lib/pictures.
 */
export { topicLook as topicScene } from '@/lib/pictures/looks';
/** A picture somebody chose. The old stock one (`category_default.png`, `topics_default.png`) says nothing, so the drawing stands in. */
export const ownPicture = (url: string | null | undefined): string | null => (url && !/_default\.\w+$/.test(url) ? url : null);
