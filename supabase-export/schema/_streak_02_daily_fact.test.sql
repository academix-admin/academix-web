-- _streak_02 TEST (dry run).
BEGIN;

-- Facts of the day: Academix's own short facts, never a quiz question's answer (practice and paid
-- games stay unspoiled). Text in each language, as everywhere ({"en": ..., "fr": ...}). Edit rows,
-- add rows, or set daily_fact_active false; the day's fact follows.
CREATE TABLE IF NOT EXISTS public.daily_fact_table (
  daily_fact_id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  daily_fact_number     int         NOT NULL UNIQUE,
  daily_fact_identity   jsonb       NOT NULL,
  daily_fact_topic      jsonb       NOT NULL DEFAULT '{}'::jsonb,
  daily_fact_active     boolean     NOT NULL DEFAULT true,
  daily_fact_created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.daily_fact_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.daily_fact_table FROM PUBLIC, anon, authenticated;

INSERT INTO public.daily_fact_table (daily_fact_number, daily_fact_identity, daily_fact_topic) VALUES
  (1, '{"en": "Water boils at 100 °C at sea level. High on a mountain it boils at a lower temperature, because the air pressure is lower.", "fr": "L''eau bout à 100 °C au niveau de la mer. En haute montagne, elle bout à une température plus basse, car la pression de l''air est plus faible."}'::jsonb, '{"en": "Science", "fr": "Sciences"}'::jsonb),
  (2, '{"en": "Light from the Sun takes about 8 minutes to reach the Earth.", "fr": "La lumière du Soleil met environ 8 minutes pour atteindre la Terre."}'::jsonb, '{"en": "Space", "fr": "Espace"}'::jsonb),
  (3, '{"en": "Nigeria became independent on 1 October 1960 and a republic on 1 October 1963.", "fr": "Le Nigeria est devenu indépendant le 1er octobre 1960 et une république le 1er octobre 1963."}'::jsonb, '{"en": "Nigeria", "fr": "Nigeria"}'::jsonb),
  (4, '{"en": "Abuja replaced Lagos as Nigeria''s capital in December 1991.", "fr": "Abuja a remplacé Lagos comme capitale du Nigeria en décembre 1991."}'::jsonb, '{"en": "Nigeria", "fr": "Nigeria"}'::jsonb),
  (5, '{"en": "The River Niger, about 4,180 km long, is the longest river in West Africa.", "fr": "Le fleuve Niger, long d''environ 4 180 km, est le plus long fleuve d''Afrique de l''Ouest."}'::jsonb, '{"en": "Geography", "fr": "Géographie"}'::jsonb),
  (6, '{"en": "The three angles of any triangle drawn on a flat surface add up to 180 degrees.", "fr": "Les trois angles d''un triangle tracé sur une surface plane font toujours 180 degrés au total."}'::jsonb, '{"en": "Maths", "fr": "Mathématiques"}'::jsonb),
  (7, '{"en": "Octopuses have three hearts.", "fr": "Les pieuvres ont trois cœurs."}'::jsonb, '{"en": "Biology", "fr": "Biologie"}'::jsonb),
  (8, '{"en": "Mount Kilimanjaro in Tanzania, at 5,895 m, is the highest mountain in Africa.", "fr": "Le Kilimandjaro, en Tanzanie, culmine à 5 895 m : c''est la plus haute montagne d''Afrique."}'::jsonb, '{"en": "Geography", "fr": "Géographie"}'::jsonb),
  (9, '{"en": "The Sahara is the largest hot desert in the world.", "fr": "Le Sahara est le plus grand désert chaud du monde."}'::jsonb, '{"en": "Geography", "fr": "Géographie"}'::jsonb),
  (10, '{"en": "Leaves look green because chlorophyll absorbs red and blue light and reflects green.", "fr": "Les feuilles sont vertes parce que la chlorophylle absorbe la lumière rouge et bleue et renvoie le vert."}'::jsonb, '{"en": "Biology", "fr": "Biologie"}'::jsonb),
  (11, '{"en": "The word \"algorithm\" comes from the name of al-Khwarizmi, a Persian mathematician of the 9th century.", "fr": "Le mot « algorithme » vient du nom d''al-Khwarizmi, un mathématicien persan du IXe siècle."}'::jsonb, '{"en": "Maths", "fr": "Mathématiques"}'::jsonb),
  (12, '{"en": "Sound travels about 343 metres a second in air at 20 °C, and about four times faster in water.", "fr": "Le son parcourt environ 343 mètres par seconde dans l''air à 20 °C, et environ quatre fois plus vite dans l''eau."}'::jsonb, '{"en": "Science", "fr": "Sciences"}'::jsonb),
  (13, '{"en": "The air we breathe is about 78% nitrogen and 21% oxygen.", "fr": "L''air que nous respirons contient environ 78 % d''azote et 21 % d''oxygène."}'::jsonb, '{"en": "Science", "fr": "Sciences"}'::jsonb),
  (14, '{"en": "Lake Victoria is the largest lake in Africa by area.", "fr": "Le lac Victoria est le plus grand lac d''Afrique par sa superficie."}'::jsonb, '{"en": "Geography", "fr": "Géographie"}'::jsonb),
  (15, '{"en": "The Nok culture of central Nigeria made terracotta sculptures more than 2,000 years ago.", "fr": "La culture Nok, au centre du Nigeria, a créé des sculptures en terre cuite il y a plus de 2 000 ans."}'::jsonb, '{"en": "History", "fr": "Histoire"}'::jsonb),
  (16, '{"en": "Your brain is about 2% of your body weight but uses about 20% of its energy.", "fr": "Le cerveau représente environ 2 % du poids du corps mais consomme environ 20 % de son énergie."}'::jsonb, '{"en": "Biology", "fr": "Biologie"}'::jsonb),
  (17, '{"en": "A prime number has exactly two factors, 1 and itself. That is why 1 is not a prime number.", "fr": "Un nombre premier a exactement deux diviseurs, 1 et lui-même. C''est pourquoi 1 n''est pas un nombre premier."}'::jsonb, '{"en": "Maths", "fr": "Mathématiques"}'::jsonb),
  (18, '{"en": "The Great Pyramid of Giza was the tallest structure built by people for more than 3,800 years.", "fr": "La Grande Pyramide de Gizeh a été la plus haute construction humaine pendant plus de 3 800 ans."}'::jsonb, '{"en": "History", "fr": "Histoire"}'::jsonb),
  (19, '{"en": "Venus spins the opposite way to most planets, so there the Sun rises in the west.", "fr": "Vénus tourne dans le sens inverse de la plupart des planètes : le Soleil s''y lève à l''ouest."}'::jsonb, '{"en": "Space", "fr": "Espace"}'::jsonb),
  (20, '{"en": "In 1986 Wole Soyinka became the first African to win the Nobel Prize in Literature.", "fr": "En 1986, Wole Soyinka est devenu le premier Africain à recevoir le prix Nobel de littérature."}'::jsonb, '{"en": "Literature", "fr": "Littérature"}'::jsonb),
  (21, '{"en": "Diamond and the graphite in a pencil are both pure carbon. Only the way their atoms are arranged is different.", "fr": "Le diamant et le graphite d''un crayon sont tous deux du carbone pur. Seule la disposition de leurs atomes diffère."}'::jsonb, '{"en": "Science", "fr": "Sciences"}'::jsonb),
  (22, '{"en": "To a botanist, a banana is a berry and a strawberry is not.", "fr": "Pour un botaniste, la banane est une baie, mais pas la fraise."}'::jsonb, '{"en": "Biology", "fr": "Biologie"}'::jsonb),
  (23, '{"en": "Ethiopia keeps its own calendar, which runs about seven to eight years behind the one most of the world uses.", "fr": "L''Éthiopie utilise son propre calendrier, en retard d''environ sept à huit ans sur celui utilisé dans la plupart du monde."}'::jsonb, '{"en": "History", "fr": "Histoire"}'::jsonb),
  (24, '{"en": "x% of y is always the same as y% of x. So 8% of 50 is 50% of 8, which is 4.", "fr": "x % de y est toujours égal à y % de x. Ainsi, 8 % de 50 valent 50 % de 8, soit 4."}'::jsonb, '{"en": "Maths", "fr": "Mathématiques"}'::jsonb),
  (25, '{"en": "Antibiotics fight bacteria. They do not work against viruses, such as those that cause the common cold.", "fr": "Les antibiotiques combattent les bactéries. Ils sont sans effet contre les virus, comme ceux du rhume."}'::jsonb, '{"en": "Health", "fr": "Santé"}'::jsonb),
  (26, '{"en": "Mansa Musa, who ruled the Mali Empire in the 14th century, is often described as one of the richest people in history.", "fr": "Mansa Moussa, souverain de l''empire du Mali au XIVe siècle, est souvent décrit comme l''une des personnes les plus riches de l''histoire."}'::jsonb, '{"en": "History", "fr": "Histoire"}'::jsonb),
  (27, '{"en": "The Moon has no wind or rain, so astronauts'' footprints there can last for a very long time.", "fr": "Il n''y a ni vent ni pluie sur la Lune : les traces de pas des astronautes peuvent y rester très longtemps."}'::jsonb, '{"en": "Space", "fr": "Espace"}'::jsonb),
  (28, '{"en": "An adult human skeleton has 206 bones.", "fr": "Le squelette d''un adulte compte 206 os."}'::jsonb, '{"en": "Biology", "fr": "Biologie"}'::jsonb),
  (29, '{"en": "QR in QR code stands for Quick Response.", "fr": "QR, dans code QR, signifie Quick Response, « réponse rapide »."}'::jsonb, '{"en": "Technology", "fr": "Technologie"}'::jsonb),
  (30, '{"en": "Going over something again a day later, then a few days after, helps you remember it far longer than reading it many times in one go.", "fr": "Revoir une notion le lendemain, puis quelques jours plus tard, aide à la retenir bien plus longtemps que la relire plusieurs fois d''un coup."}'::jsonb, '{"en": "How we learn", "fr": "Comment on apprend"}'::jsonb),
  (31, '{"en": "Trying to recall an answer before you check it helps you remember it better than just reading it again.", "fr": "Essayer de retrouver une réponse avant de la vérifier aide à mieux la retenir que la relire simplement."}'::jsonb, '{"en": "How we learn", "fr": "Comment on apprend"}'::jsonb)
ON CONFLICT (daily_fact_number) DO NOTHING;

-- Today's fact: the same one for everyone on a day, in turn through the active facts.
CREATE OR REPLACE FUNCTION public.get_daily_fact(p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  WITH active AS (
    SELECT f.*, row_number() OVER (ORDER BY f.daily_fact_number) - 1 AS i, count(*) OVER () AS n
    FROM daily_fact_table f WHERE f.daily_fact_active
  )
  SELECT COALESCE((
    SELECT jsonb_build_object(
      'status', 'DailyFact.ready',
      'daily_fact_id', a.daily_fact_id,
      'daily_fact_number', a.daily_fact_number,
      'daily_fact_text', (SELECT translation FROM translate(a.daily_fact_identity, p_locale)),
      'daily_fact_topic', (SELECT translation FROM translate(a.daily_fact_topic, p_locale)),
      'daily_fact_date', to_char(CURRENT_DATE, 'YYYY-MM-DD'))
    FROM active a
    WHERE a.i = ((CURRENT_DATE - DATE '2026-01-01') % a.n)
  ), jsonb_build_object('status', 'DailyFact.none'))
$function$;
REVOKE ALL ON FUNCTION public.get_daily_fact(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_daily_fact(text) TO anon, authenticated, service_role;

DO $test$
DECLARE en jsonb; fr jsonb; n int;
BEGIN
  SELECT count(*) INTO n FROM daily_fact_table;
  en := get_daily_fact('en'); fr := get_daily_fact('fr');
  IF en->>'status' <> 'DailyFact.ready' OR fr->>'daily_fact_number' <> en->>'daily_fact_number' OR en->>'daily_fact_text' = fr->>'daily_fact_text' THEN
    RAISE EXCEPTION 'TEST: % / %', en, fr;
  END IF;
  RAISE EXCEPTION 'DRYRUN_OK facts=% today=% en=% fr=%', n, en->>'daily_fact_number', en->>'daily_fact_text', fr->>'daily_fact_text';
END
$test$;
ROLLBACK;
