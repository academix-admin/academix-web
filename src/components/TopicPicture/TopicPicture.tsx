'use client';

import { useState } from 'react';
import Image from 'next/image';
import FeedScene from '@/components/FeedScene/FeedScene';
import { ownPicture, topicScene } from '@/lib/feed/topic-scene';
import styles from './TopicPicture.module.css';

/** A topic's own image, or the drawing that suits its name (also when the image won't load). Never initials. */
export default function TopicPicture({ topic, image: given, size = 48 }: { topic: string; image?: string | null; size?: number }) {
  const [broken, setBroken] = useState<string | null>(null);
  const image = ownPicture(given);
  return (
    <span className={styles.pic} style={{ width: size, height: size, borderRadius: Math.round(size * 0.28) }} aria-hidden="true">
      {image && broken !== image ? <Image src={image} alt="" width={size} height={size} onError={() => setBroken(image)} /> : <FeedScene scene={topicScene(topic)} still />}
    </span>
  );
}
