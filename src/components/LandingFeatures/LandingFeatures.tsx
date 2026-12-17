'use client';
import { renderBoldMarkup } from '@/utils/richText';
import styles from './LandingFeatures.module.css';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';

export default function LandingFeatures() {
  const { theme, applyTheme } = useTheme();
  const { t } = useLanguage();


  const featuresConfig = [
    {
      title: 'Are you an Academix?',
      description:
        'Get a profile with academix and become an *ACADEMIX STUDENT*, *ACADEMIX CREATOR*, *ACADEMIX REVIEWER* and more...',
      imageUrl: '/assets/image/l/1.jpg',
    },
    {
      title: 'How is my Revenue?',
      description:
        'Earn from academix in the *roles you earn*: start as a student, and your record takes you to creator, reviewer and beyond.',
      imageUrl: '/assets/image/l/2.png',
    },
    {
      title: 'Redeem Code',
      description:
        'A *payment code* to be redeemed with *game play* and some *set of rules*.',
      imageUrl: '/assets/image/l/3.jpg',
    },
    {
      title: 'Academix Streaks',
      description:
        'Stay *consistent* — stay active in a defined row of days and redeem your code. Break the streak? Start again *stronger*.',
      imageUrl: '/assets/image/l/4.jpg',
    },
    {
      title: 'Academix Ratio',
      description:
        'We *measure* how well you *engage*, *perform* and *grow*. A fair system to know how you *compare* to others.',
    },
{
  title: 'Contribution & Review',
  description:
    'Create quality quizzes and help approve others. Earn as a *creator* or *reviewer* and shape the learning space.',
},
{
  title: 'Referral',
  description:
    'Refer a friend. *They top-up*, you earn a *redeem code* for a game play. They must *play* before *withdrawing.*',
},
{
  title: 'Withdraw & Top Up',
  description:
    'Easily *add ADC* tokens to join games or *withdraw* your earnings with supported payment methods. Simple and instant.',
},
{
  title: 'What’s Next?',
  description:
    'Expect more with *live events*, *daily spins*, *custom challenges*, and *Academix Facts* — all coming soon.',
}
  ];

  return (
    <div className={styles.lsf_span}>
      <div className={styles.badge}>Features</div>
      <h1 className={`${applyTheme(styles, 'title')}`}>{t('laas_platform')}</h1>
      <h4 className={`${applyTheme(styles, 'description')}`}>
        {t('laas_plat_desc')}
      </h4>

      <div className={styles.featuresContainer}>
        {featuresConfig.map((feature, index) => {
          return (
            <div
              key={index}
              className={styles.featureCard}
            >
              <div className={styles.featureContent}>
                {feature.imageUrl && (
                  <img
                    src={feature.imageUrl}
                    alt=""
                    className={styles.featureImage}
                  />
                )}
                <div className={styles.featureText}>
                  <h3
                    className={styles.featureTitle}
                  >
                    {feature.title}
                  </h3>
                  <p
                    className={styles.featureDescription}
                  >
                    {renderBoldMarkup(feature.description)}
                  </p>
                </div>
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
