import type { BackendHomeEngagementProgress, BackendUserEngagementModel } from '@academix-admin/domain-types';
export type { BackendHomeEngagementProgress, BackendUserEngagementModel };

/** _rewards_01 (22 Dec 2026): sent by get_user_engagement, not yet in domain-types. */
interface BackendLevelCredit {
  level?: number; amount?: number; redeem_code_id?: string | null; redeem_code_value?: string | null;
  redeem_code_expires?: string | null; used?: boolean; expired?: boolean;
}
type BackendEngagement = BackendUserEngagementModel & {
  user_engagement_level_credit?: BackendLevelCredit | null;
  user_engagement_next_level_credit?: number | null;
};

/** The play credit your latest level gave: a code, valid 7 days (owner, 22 Dec: level x 50). */
export interface LevelCredit {
  level: number; amount: number; code: string | null; expires: string | null; used: boolean; expired: boolean;
}
interface HomeEngagementProgress {
  currentPoints: number;
  engagementLevelsId: number;
  pointsToNextLevel: number;
  currentProgressPercent: number;
  nextEngagementLevelsId: number;
  engagementLevelsIdentity: string;
  nextEngagementLevelsIdentity: string;
}

export class UserEngagementModel {
  userEngagementTotalTime: number;
  userEngagementTotalQuestions: number;
  userEngagementProgressWinCount: number;
  userEngagementProgressTime: number;
  userEngagementProgressQuestions: number;
  userEngagementProgressQuizCount: number;
  userEngagementProgressPointsDetails: HomeEngagementProgress;
  userEngagementLevelCredit: LevelCredit | null;
  /** What reaching the next level pays (null at the top level). */
  userEngagementNextLevelCredit: number | null;
  private readonly raw: BackendEngagement | null;

  constructor(data?: BackendEngagement | null) {
    this.raw = data ?? null;
    const lc = data?.user_engagement_level_credit;
    this.userEngagementLevelCredit = lc
      ? { level: lc.level ?? 0, amount: Number(lc.amount ?? 0), code: lc.redeem_code_value ?? null,
          expires: lc.redeem_code_expires ?? null, used: !!lc.used, expired: !!lc.expired }
      : null;
    this.userEngagementNextLevelCredit = data?.user_engagement_next_level_credit ?? null;
    this.userEngagementTotalTime = data?.user_engagement_total_time ?? 0;
    this.userEngagementTotalQuestions = data?.user_engagement_total_questions ?? 0;
    this.userEngagementProgressWinCount = data?.user_engagement_progress_win_count ?? 0;
    this.userEngagementProgressTime = data?.user_engagement_progress_time ?? 0;
    this.userEngagementProgressQuestions = data?.user_engagement_progress_questions ?? 0;
    this.userEngagementProgressQuizCount = data?.user_engagement_progress_quiz_count ?? 0;

    const points = data?.user_engagement_progress_points_details;
    this.userEngagementProgressPointsDetails = points
      ? {
          currentPoints: points.current_points ?? 0,
          engagementLevelsId: points.engagement_levels_id ?? 0,
          pointsToNextLevel: points.points_to_next_level ?? 0,
          currentProgressPercent: points.current_progress_percent ?? 0,
          nextEngagementLevelsId: points.next_engagement_levels_id ?? 0,
          engagementLevelsIdentity: points.engagement_levels_identity ?? "",
          nextEngagementLevelsIdentity: points.next_engagement_levels_identity ?? "",
        }
      : {
          currentPoints: 0,
          engagementLevelsId: 0,
          pointsToNextLevel: 0,
          currentProgressPercent: 0,
          nextEngagementLevelsId: 0,
          engagementLevelsIdentity: "",
          nextEngagementLevelsIdentity: "",
        };
  }

  copyWith(data: Partial<UserEngagementModel>): UserEngagementModel {
    return new UserEngagementModel({
      user_engagement_level_credit: this.raw?.user_engagement_level_credit ?? null,
      user_engagement_next_level_credit: this.raw?.user_engagement_next_level_credit ?? null,
      user_engagement_total_time:
        data.userEngagementTotalTime !== undefined
          ? data.userEngagementTotalTime
          : this.userEngagementTotalTime,
      user_engagement_total_questions:
        data.userEngagementTotalQuestions !== undefined
          ? data.userEngagementTotalQuestions
          : this.userEngagementTotalQuestions,
      user_engagement_progress_win_count:
        data.userEngagementProgressWinCount !== undefined
          ? data.userEngagementProgressWinCount
          : this.userEngagementProgressWinCount,
      user_engagement_progress_time:
        data.userEngagementProgressTime !== undefined
          ? data.userEngagementProgressTime
          : this.userEngagementProgressTime,
      user_engagement_progress_questions:
        data.userEngagementProgressQuestions !== undefined
          ? data.userEngagementProgressQuestions
          : this.userEngagementProgressQuestions,
      user_engagement_progress_quiz_count:
        data.userEngagementProgressQuizCount !== undefined
          ? data.userEngagementProgressQuizCount
          : this.userEngagementProgressQuizCount,
      user_engagement_progress_points_details: data.userEngagementProgressPointsDetails
        ? {
            current_points: data.userEngagementProgressPointsDetails.currentPoints,
            engagement_levels_id: data.userEngagementProgressPointsDetails.engagementLevelsId,
            points_to_next_level: data.userEngagementProgressPointsDetails.pointsToNextLevel,
            current_progress_percent:
              data.userEngagementProgressPointsDetails.currentProgressPercent,
            next_engagement_levels_id:
              data.userEngagementProgressPointsDetails.nextEngagementLevelsId,
            engagement_levels_identity:
              data.userEngagementProgressPointsDetails.engagementLevelsIdentity,
            next_engagement_levels_identity:
              data.userEngagementProgressPointsDetails.nextEngagementLevelsIdentity,
          }
        : this.userEngagementProgressPointsDetails
        ? {
            current_points: this.userEngagementProgressPointsDetails.currentPoints,
            engagement_levels_id: this.userEngagementProgressPointsDetails.engagementLevelsId,
            points_to_next_level: this.userEngagementProgressPointsDetails.pointsToNextLevel,
            current_progress_percent:
              this.userEngagementProgressPointsDetails.currentProgressPercent,
            next_engagement_levels_id:
              this.userEngagementProgressPointsDetails.nextEngagementLevelsId,
            engagement_levels_identity:
              this.userEngagementProgressPointsDetails.engagementLevelsIdentity,
            next_engagement_levels_identity:
              this.userEngagementProgressPointsDetails.nextEngagementLevelsIdentity,
          }
        : {
            current_points: 0,
            engagement_levels_id: 0,
            points_to_next_level: 0,
            current_progress_percent: 0,
            next_engagement_levels_id: 0,
            engagement_levels_identity: "",
            next_engagement_levels_identity: "",
          },
    });
  }
}