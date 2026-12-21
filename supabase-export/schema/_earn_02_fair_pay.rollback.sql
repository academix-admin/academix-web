BEGIN;
UPDATE public.challenge_table SET challenge_creator_share = 3.33, challenge_reviewer_share = 3.33 WHERE challenge_id = 'fe959458-d7f5-4a04-8418-0c7a07538c51';
UPDATE public.challenge_table SET challenge_creator_share = 4, challenge_reviewer_share = 4 WHERE challenge_id = '9abc8126-e2ef-42ee-a19c-2a95a599e938';
UPDATE public.challenge_table SET challenge_creator_share = 5, challenge_reviewer_share = 5 WHERE challenge_id = 'e7ff7c0c-80bb-45da-9bd5-3c7fdc1320af';
CREATE OR REPLACE FUNCTION public._invite_rules() RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $function$ SELECT jsonb_build_object('share', 0.05, 'first_quiz_each', 50, 'deposit_rate', 0.10, 'deposit_cap', 300, 'credit_days', 7) $function$;
COMMIT;
