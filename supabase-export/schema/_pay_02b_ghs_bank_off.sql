-- _pay_02b: GHS bank-transfer top-up off (make_payment has no GHS bank-transfer path on v4).
BEGIN;
UPDATE payment_method_table SET payment_method_buy_active = FALSE WHERE payment_method_id = 'cab89008-ca88-41a4-93b6-fa6d47ec9b3f';
COMMIT;
