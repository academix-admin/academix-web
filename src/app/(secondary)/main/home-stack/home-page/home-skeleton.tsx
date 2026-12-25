import cols from '@/styles/page-columns.module.css';
import { Bone, Row, Skeleton, SkeletonList } from '@/components/Skeleton/Skeleton';
import styles from './home-page.module.css';

/** Home's shape: the level card, the three buttons, today's two figures, then the history. */
export default function HomeSkeleton({ label }: { label: string }) {
  return (
    <Skeleton label={label} className={styles.skeleton}>
      <span className={`${cols.cols} ${styles.skeletonCols}`}>
        <span className={cols.lead}>
          <Bone h={150} r={16} />
          <Row><Bone h={92} r={16} /><Bone h={92} r={16} /><Bone h={92} r={16} /></Row>
          <Row><Bone h={78} r={14} /><Bone h={78} r={14} /></Row>
        </span>
        <span className={cols.rest}><SkeletonList rows={5} /></span>
      </span>
    </Skeleton>
  );
}
