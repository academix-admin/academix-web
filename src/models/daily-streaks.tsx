import type { BackendDailyStreaksModel, BackendRewardRedeemCodeModel } from '@academix-admin/domain-types';
export type { BackendDailyStreaksModel, BackendRewardRedeemCodeModel };
// --- Backend Interfaces ---
// --- Frontend Interfaces ---
export interface RewardRedeemCodeModel {
  id?: string;
  value?: string;
  expires?: string;
}

/**
 * The streak they are on now: today's count once today is kept, else yesterday's while it can still go on. Never the biggest of the week:
 * after a missed day that is the streak they lost.
 */
export function streakNow(days: Pick<DailyStreaksModel, 'dailyStreaksStatus' | 'dailyStreaksCreatedAt' | 'dailyStreaksCount' | 'dailyStreaksReached'>[]): number {
  const i = days.findIndex((d) => d.dailyStreaksStatus === 'today'), today = days[i], before = days[i - 1];
  if (today?.dailyStreaksCreatedAt) return today.dailyStreaksCount;
  return before?.dailyStreaksCreatedAt && !before.dailyStreaksReached ? before.dailyStreaksCount : 0;
}

export class DailyStreaksModel {
  dailyStreaksDate: string;
  dailyStreaksStatus: string;
  dailyStreaksCreatedAt?: string;
  dailyStreaksDateNumber: number;
  dailyStreaksCount: number;
  dailyStreaksMax: number;
  /** The play credit a full streak pays (your role's), when the server sends it. */
  dailyStreaksReward: number | null;
  dailyStreaksAwarded: number;
  dailyStreaksReached: boolean;
  rewardRedeemCodeModel?: RewardRedeemCodeModel;

  constructor(data?: BackendDailyStreaksModel | null) {
    this.dailyStreaksDate = data?.daily_streaks_date ?? "";
    this.dailyStreaksStatus = data?.daily_streaks_status ?? "";
    this.dailyStreaksCreatedAt = data?.daily_streaks_created_at ?? undefined;
    this.dailyStreaksDateNumber = data?.daily_streaks_date_number ?? 0;
    this.dailyStreaksCount = data?.daily_streaks_count ?? 0;
    this.dailyStreaksMax = data?.daily_streaks_max ?? 0;
    // Not in @academix-admin/domain-types yet (added with the streak-reward migration); read narrowly.
    this.dailyStreaksReward = (data as { daily_streaks_reward?: number | null } | undefined)?.daily_streaks_reward ?? null;
    this.dailyStreaksAwarded = data?.daily_streaks_awarded ?? 0;
    this.dailyStreaksReached = data?.daily_streaks_reached ?? false;

    const redeem = data?.redeem_code_details;
    this.rewardRedeemCodeModel = redeem
      ? {
          id: redeem.redeem_code_id ?? undefined,
          value: redeem.redeem_code_value ?? undefined,
          expires: redeem.redeem_code_expires ?? undefined,
        }
      : undefined;
  }

  copyWith(data: Partial<DailyStreaksModel>): DailyStreaksModel {
    const backendData: BackendDailyStreaksModel = {
      daily_streaks_date: data.dailyStreaksDate ?? this.dailyStreaksDate,
      daily_streaks_status: data.dailyStreaksStatus ?? this.dailyStreaksStatus,
      daily_streaks_created_at:
        data.dailyStreaksCreatedAt ?? this.dailyStreaksCreatedAt ?? null,
      daily_streaks_date_number:
        data.dailyStreaksDateNumber ?? this.dailyStreaksDateNumber,
      daily_streaks_count: data.dailyStreaksCount ?? this.dailyStreaksCount,
      daily_streaks_max: data.dailyStreaksMax ?? this.dailyStreaksMax,
      daily_streaks_awarded: data.dailyStreaksAwarded ?? this.dailyStreaksAwarded,
      daily_streaks_reached: data.dailyStreaksReached ?? this.dailyStreaksReached,
      redeem_code_details: data.rewardRedeemCodeModel
        ? {
            redeem_code_id: data.rewardRedeemCodeModel.id ?? null,
            redeem_code_value: data.rewardRedeemCodeModel.value ?? null,
            redeem_code_expires: data.rewardRedeemCodeModel.expires ?? null,
          }
        : this.rewardRedeemCodeModel
        ? {
            redeem_code_id: this.rewardRedeemCodeModel.id ?? null,
            redeem_code_value: this.rewardRedeemCodeModel.value ?? null,
            redeem_code_expires: this.rewardRedeemCodeModel.expires ?? null,
          }
        : null,
    };

    return new DailyStreaksModel(backendData);
  }
}
