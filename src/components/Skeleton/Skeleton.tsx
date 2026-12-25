import styles from './Skeleton.module.css';

/**
 * A page's shape while its first data is on the way: the same blocks, in the same places, as what will
 * replace them. Read out as "Loading" once, never block by block.
 */
export function Skeleton({ label, className, children }: { label: string; className?: string; children: React.ReactNode }) {
  return (
    <div role="status" aria-label={label} className={className}>
      <div aria-hidden="true" className={styles.group}>{children}</div>
    </div>
  );
}

export function Bone({ w = '100%', h, r = 8 }: { w?: number | string; h: number; r?: number | string }) {
  return <span className={styles.bone} style={{ width: w, height: h, borderRadius: r }} />;
}

export function Row({ children, className }: { children: React.ReactNode; className?: string }) {
  return <span className={`${styles.row} ${className ?? ''}`}>{children}</span>;
}

/** A title, then a boxed list of rows with a round picture and two lines. */
export function SkeletonList({ rows = 4 }: { rows?: number }) {
  return (
    <span className={styles.stack}>
      <Bone w={140} h={20} />
      {Array.from({ length: rows }, (_, i) => (
        <Row key={i}><Bone w={44} h={44} r="50%" /><span className={styles.lines}><Bone w={i % 2 ? '55%' : '70%'} h={14} /><Bone w="38%" h={12} /></span></Row>
      ))}
    </span>
  );
}

/** A tab's body: one list on a phone, two side by side on a wide page, on the pages' own edge. */
export function PageSkeleton({ label, rows = 4 }: { label: string; rows?: number }) {
  return (
    <Skeleton label={label} className={styles.page}>
      <span className={styles.columns}><SkeletonList rows={rows} /><SkeletonList rows={rows} /></span>
    </Skeleton>
  );
}
