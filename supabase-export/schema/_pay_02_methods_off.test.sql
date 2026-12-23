BEGIN;
UPDATE payment_method_table SET payment_method_buy_active = FALSE, payment_method_sell_active = FALSE
 WHERE payment_method_id IN ('df23ea4d-fb3c-4483-89ba-b3b4bb56278d', '1655c953-499a-43bb-80e8-9bb0b265bfa5', '92bf53a6-fc67-428a-bcf8-ac1dd1df306e', '719800a5-025a-43a0-bd5d-2f35e7de6c5c', '51406bbd-bbe9-4e17-8f2d-6ed99881b78e', 'a2575d83-08e9-46c0-b294-c8bc4fc7a311', '0c8b826e-76ac-428b-b9c6-6a72b9937704', 'c3109085-6e23-40fb-9586-41232e9d1456', '7a4b1964-a338-447c-9c23-134efe7498d1', 'ddfdffa9-533e-49b2-a475-435494146bec', '08767233-af2c-4b37-b51e-bce8adad5870', '7b678731-2024-4357-8da1-4e61c9295f1a', 'ce9cae16-4b00-49ba-ab6f-eaffc4bfa8d5', '82556fe3-2701-4815-9f3a-e5412350c9b4', '9e5bc6b2-3543-4b5b-b60b-5e34768e17e0', 'e0dcc67c-fb3a-464d-8110-a22cbcda6a8c', 'e7035df9-a026-400c-88bd-a7c1e38481cd', '1e631d36-1d71-481a-b705-d210fead7f4f', 'c3c67a22-727f-4d32-82b2-3eb347fbcf1b', 'd3f55308-ee92-48d3-a35a-e6e1ab70087d');
DO $t$ BEGIN
  IF (SELECT count(*) FROM payment_method_table WHERE payment_method_id IN ('df23ea4d-fb3c-4483-89ba-b3b4bb56278d', '1655c953-499a-43bb-80e8-9bb0b265bfa5', '92bf53a6-fc67-428a-bcf8-ac1dd1df306e', '719800a5-025a-43a0-bd5d-2f35e7de6c5c', '51406bbd-bbe9-4e17-8f2d-6ed99881b78e', 'a2575d83-08e9-46c0-b294-c8bc4fc7a311', '0c8b826e-76ac-428b-b9c6-6a72b9937704', 'c3109085-6e23-40fb-9586-41232e9d1456', '7a4b1964-a338-447c-9c23-134efe7498d1', 'ddfdffa9-533e-49b2-a475-435494146bec', '08767233-af2c-4b37-b51e-bce8adad5870', '7b678731-2024-4357-8da1-4e61c9295f1a', 'ce9cae16-4b00-49ba-ab6f-eaffc4bfa8d5', '82556fe3-2701-4815-9f3a-e5412350c9b4', '9e5bc6b2-3543-4b5b-b60b-5e34768e17e0', 'e0dcc67c-fb3a-464d-8110-a22cbcda6a8c', 'e7035df9-a026-400c-88bd-a7c1e38481cd', '1e631d36-1d71-481a-b705-d210fead7f4f', 'c3c67a22-727f-4d32-82b2-3eb347fbcf1b', 'd3f55308-ee92-48d3-a35a-e6e1ab70087d') AND (payment_method_buy_active OR payment_method_sell_active)) <> 0 THEN RAISE EXCEPTION 'TEST still on after switching off'; END IF;
  IF (SELECT count(*) FROM payment_method_table pm JOIN payment_wallet_table pw ON pw.payment_wallet_id = pm.payment_wallet_id
      WHERE pw.payment_wallet_currency = 'NGN' AND pm.payment_method_checker IN ('PaymentMethod.private_account', 'PaymentMethod.ussd', 'PaymentMethod.opay') AND pm.payment_method_buy_active) <> 3
     THEN RAISE EXCEPTION 'TEST an NGN top-up method was touched'; END IF;
  IF NOT EXISTS (SELECT 1 FROM payment_method_table pm JOIN payment_wallet_table pw ON pw.payment_wallet_id = pm.payment_wallet_id
      WHERE pw.payment_wallet_currency = 'NGN' AND pm.payment_method_checker = 'PaymentMethod.bank_transfer' AND pm.payment_method_sell_active)
     THEN RAISE EXCEPTION 'TEST NGN withdrawals were touched'; END IF;
END $t$;
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'df23ea4d-fb3c-4483-89ba-b3b4bb56278d';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '1655c953-499a-43bb-80e8-9bb0b265bfa5';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '92bf53a6-fc67-428a-bcf8-ac1dd1df306e';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '719800a5-025a-43a0-bd5d-2f35e7de6c5c';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '51406bbd-bbe9-4e17-8f2d-6ed99881b78e';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'a2575d83-08e9-46c0-b294-c8bc4fc7a311';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '0c8b826e-76ac-428b-b9c6-6a72b9937704';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'c3109085-6e23-40fb-9586-41232e9d1456';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '7a4b1964-a338-447c-9c23-134efe7498d1';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'ddfdffa9-533e-49b2-a475-435494146bec';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '08767233-af2c-4b37-b51e-bce8adad5870';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = FALSE WHERE payment_method_id = '7b678731-2024-4357-8da1-4e61c9295f1a';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'ce9cae16-4b00-49ba-ab6f-eaffc4bfa8d5';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '82556fe3-2701-4815-9f3a-e5412350c9b4';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '9e5bc6b2-3543-4b5b-b60b-5e34768e17e0';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'e0dcc67c-fb3a-464d-8110-a22cbcda6a8c';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'e7035df9-a026-400c-88bd-a7c1e38481cd';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = '1e631d36-1d71-481a-b705-d210fead7f4f';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'c3c67a22-727f-4d32-82b2-3eb347fbcf1b';
UPDATE payment_method_table SET payment_method_buy_active = TRUE, payment_method_sell_active = TRUE WHERE payment_method_id = 'd3f55308-ee92-48d3-a35a-e6e1ab70087d';
DO $t$ BEGIN
  IF (SELECT count(*) FROM payment_method_table WHERE payment_method_id IN ('df23ea4d-fb3c-4483-89ba-b3b4bb56278d', '1655c953-499a-43bb-80e8-9bb0b265bfa5', '92bf53a6-fc67-428a-bcf8-ac1dd1df306e', '719800a5-025a-43a0-bd5d-2f35e7de6c5c', '51406bbd-bbe9-4e17-8f2d-6ed99881b78e', 'a2575d83-08e9-46c0-b294-c8bc4fc7a311', '0c8b826e-76ac-428b-b9c6-6a72b9937704', 'c3109085-6e23-40fb-9586-41232e9d1456', '7a4b1964-a338-447c-9c23-134efe7498d1', 'ddfdffa9-533e-49b2-a475-435494146bec', '08767233-af2c-4b37-b51e-bce8adad5870', '7b678731-2024-4357-8da1-4e61c9295f1a', 'ce9cae16-4b00-49ba-ab6f-eaffc4bfa8d5', '82556fe3-2701-4815-9f3a-e5412350c9b4', '9e5bc6b2-3543-4b5b-b60b-5e34768e17e0', 'e0dcc67c-fb3a-464d-8110-a22cbcda6a8c', 'e7035df9-a026-400c-88bd-a7c1e38481cd', '1e631d36-1d71-481a-b705-d210fead7f4f', 'c3c67a22-727f-4d32-82b2-3eb347fbcf1b', 'd3f55308-ee92-48d3-a35a-e6e1ab70087d') AND (payment_method_buy_active OR payment_method_sell_active)) <> 20 THEN RAISE EXCEPTION 'TEST the rollback did not turn every method back on'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK off then back on: 20 methods';
END $t$;
ROLLBACK;
