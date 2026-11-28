'use client';

import Link from 'next/link';
import { useRef, useState, type ReactNode } from 'react';
import { LearningIcon } from './LearningIcon';
import styles from './public-landing.module.css';

function MenuIcon({ open }: { open: boolean }) {
  return open ? (
    <svg viewBox="0 0 24 24" fill="none" aria-hidden="true">
      <path
        d="m6 6 12 12M18 6 6 18"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
      />
    </svg>
  ) : (
    <svg viewBox="0 0 24 24" fill="none" aria-hidden="true">
      <path
        d="M4 7h16M4 12h16M4 17h16"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
      />
    </svg>
  );
}

export function LandingHeader({
  brand, navigation, menuLabel, loginLabel, loginHref, languageLabel, languageHref, targetLanguage,
}: {
  brand: ReactNode;
  navigation: readonly (readonly [string, string])[];
  menuLabel: string;
  loginLabel: string;
  loginHref: string;
  languageLabel: string;
  languageHref: string;
  targetLanguage: 'ar' | 'en';
}) {
  const [menuOpen, setMenuOpen] = useState(false);
  const menuButton = useRef<HTMLButtonElement>(null);

  return (
    <header className={styles.siteHeader} onKeyDown={(event) => {
      if (event.key === 'Escape' && menuOpen) {
        setMenuOpen(false);
        menuButton.current?.focus();
      }
    }}>
      <div className={styles.navWrap}>
        {brand}
        <nav className={styles.desktopNav} aria-label={menuLabel}>
          {navigation.map(([label, href]) => <a key={href} href={href}>{label}</a>)}
        </nav>
        <div className={styles.navActions}>
          <Link className={styles.languageButton} href={languageHref} hrefLang={targetLanguage} lang={targetLanguage} onClick={() => setMenuOpen(false)}>
            <span className={styles.globe}><LearningIcon name="globe" size={18} /></span>
            {languageLabel}
          </Link>
          <a className={styles.loginButton} href={loginHref}>{loginLabel}</a>
          <button
            ref={menuButton}
            className={styles.menuButton}
            type="button"
            aria-expanded={menuOpen}
            aria-controls="landing-mobile-menu"
            aria-label={menuLabel}
            onClick={() => setMenuOpen(!menuOpen)}
          >
            <MenuIcon open={menuOpen} />
          </button>
        </div>
      </div>
      <nav
        id="landing-mobile-menu"
        className={menuOpen ? `${styles.mobileMenu} ${styles.mobileMenuOpen}` : styles.mobileMenu}
        aria-label={menuLabel}
        inert={!menuOpen}
      >
        {navigation.map(([label, href]) => <a key={href} href={href} onClick={() => setMenuOpen(false)}>{label}</a>)}
        <a className={styles.mobileLogin} href={loginHref}>{loginLabel}</a>
      </nav>
    </header>
  );
}
