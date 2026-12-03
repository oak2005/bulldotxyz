'use client';

import React, { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { ShieldAlert, ShieldCheck, X } from 'lucide-react';
import { AnimatePresence, motion } from 'framer-motion';
import { snappySpring, TactileButton } from '../components/MotionPrimitives';

const ATTESTATION_STORAGE_KEY = 'bulldot_testnet_non_us_attestation_v1';
const GEO_GATE_DISABLED = process.env.NEXT_PUBLIC_DISABLE_GEO_GATE === 'true';

export const US_RESTRICTION_BANNER_TEXT =
  'This testnet demo is read-only and not available to US persons. It uses mock assets with no value.';

export const US_RESTRICTION_TOOLTIP =
  'Transactions are disabled for US persons on this read-only testnet demo.';

export const ATTESTATION_STATEMENT =
  'I am not a US person, I understand this is a testnet demo with mock assets, and nothing here is an offer of securities.';

function readGeoUsCookie(): boolean {
  if (GEO_GATE_DISABLED || typeof document === 'undefined') return false;
  const entry = document.cookie
    .split('; ')
    .find((row) => row.startsWith('geo_us='));
  if (!entry) return false;
  return entry.split('=')[1] === '1';
}

function readAttestationStorage(): boolean {
  if (typeof window === 'undefined') return false;
  try {
    return window.localStorage.getItem(ATTESTATION_STORAGE_KEY) === '1';
  } catch {
    return false;
  }
}

interface UsRestrictionContextValue {
  isUsRestricted: boolean;
  hasAttested: boolean;
  restrictionTooltip: string;
  withAttestation: (action: () => void | Promise<void>) => void;
  refreshGeoStatus: () => void;
}

const UsRestrictionContext = createContext<UsRestrictionContextValue | undefined>(undefined);

export function UsRestrictionProvider({ children }: { children: React.ReactNode }) {
  const pathname = usePathname();
  const [isUsRestricted, setIsUsRestricted] = useState<boolean>(false);
  const [hasAttested, setHasAttested] = useState<boolean>(false);
  const [isModalOpen, setIsModalOpen] = useState<boolean>(false);
  const pendingActionRef = useRef<(() => void | Promise<void>) | null>(null);

  const refreshGeoStatus = useCallback(() => {
    setIsUsRestricted(readGeoUsCookie());
  }, []);

  useEffect(() => {
    refreshGeoStatus();
    setHasAttested(readAttestationStorage());
  }, [pathname, refreshGeoStatus]);

  useEffect(() => {
    const syncState = () => {
      refreshGeoStatus();
      setHasAttested(readAttestationStorage());
    };
    window.addEventListener('focus', syncState);
    document.addEventListener('visibilitychange', syncState);
    return () => {
      window.removeEventListener('focus', syncState);
      document.removeEventListener('visibilitychange', syncState);
    };
  }, [refreshGeoStatus]);

  const withAttestation = useCallback(
    (action: () => void | Promise<void>) => {
      const currentlyRestricted = readGeoUsCookie();
      if (currentlyRestricted) {
        setIsUsRestricted(true);
        return;
      }

      if (hasAttested || readAttestationStorage()) {
        setHasAttested(true);
        void action();
        return;
      }

      pendingActionRef.current = action;
      setIsModalOpen(true);
    },
    [hasAttested]
  );

  const handleConfirm = () => {
    try {
      window.localStorage.setItem(ATTESTATION_STORAGE_KEY, '1');
    } catch {
      // Ignore storage quota or privacy-mode errors gracefully
    }
    setHasAttested(true);
    setIsModalOpen(false);
    const nextAction = pendingActionRef.current;
    pendingActionRef.current = null;
    if (nextAction) {
      void nextAction();
    }
  };

  const handleCancel = () => {
    pendingActionRef.current = null;
    setIsModalOpen(false);
  };

  return (
    <UsRestrictionContext.Provider
      value={{
        isUsRestricted,
        hasAttested,
        restrictionTooltip: US_RESTRICTION_TOOLTIP,
        withAttestation,
        refreshGeoStatus,
      }}
    >
      {children}

      {/* One-time non-US & testnet demo attestation modal before first transaction */}
      <AnimatePresence>
        {isModalOpen && !isUsRestricted && (
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: 0.18 }}
            className="fixed inset-0 z-[70] flex items-center justify-center p-4 bg-black/80 backdrop-blur-md"
            role="dialog"
            aria-modal="true"
            aria-labelledby="us-attestation-title"
          >
            <motion.div
              initial={{ opacity: 0, scale: 0.96, y: 12 }}
              animate={{ opacity: 1, scale: 1, y: 0 }}
              exit={{ opacity: 0, scale: 0.96, y: 12 }}
              transition={snappySpring}
              className="bg-[#0E141C] border border-white/[0.14] rounded-2xl max-w-md w-full p-5 sm:p-6 shadow-tactile-card space-y-5"
            >
              <div className="flex items-start justify-between gap-3 pb-3 border-b border-white/[0.08]">
                <div className="flex items-center space-x-3">
                  <div className="p-2.5 rounded-xl bg-[#0052FF]/15 text-[#7CA8FF] border border-[#0052FF]/35">
                    <ShieldAlert className="w-5 h-5" strokeWidth={1.6} />
                  </div>
                  <div>
                    <h2 id="us-attestation-title" className="font-display text-base sm:text-lg font-semibold text-white">
                      Testnet Demo Acknowledgment
                    </h2>
                    <p className="text-[11px] font-mono text-muted">
                      Base Sepolia (84532) • One-time confirmation
                    </p>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={handleCancel}
                  className="text-muted hover:text-white p-1.5 rounded-lg hover:bg-white/[0.05] transition-colors"
                  aria-label="Close attestation modal"
                >
                  <X className="w-4 h-4" strokeWidth={1.75} />
                </button>
              </div>

              <div className="p-4 rounded-xl bg-[#080B10] border border-white/[0.08] space-y-3 text-xs leading-relaxed text-ink">
                <p className="font-medium text-white">&ldquo;{ATTESTATION_STATEMENT}&rdquo;</p>
                <p className="text-[11px] text-muted">
                  All tokens and stock feeds on this Base Sepolia demo are mock assets with zero monetary value. By continuing, you also acknowledge our{' '}
                  <Link
                    href="/terms"
                    onClick={handleCancel}
                    className="text-[#00E599] underline hover:text-white"
                  >
                    Terms &amp; Disclosures
                  </Link>
                  .
                </p>
              </div>

              <div className="flex items-center justify-end gap-2.5 pt-1">
                <TactileButton
                  variant="secondary"
                  onClick={handleCancel}
                  className="px-4 py-2.5 text-xs"
                >
                  Cancel
                </TactileButton>
                <TactileButton
                  variant="emerald"
                  onClick={handleConfirm}
                  className="px-4 py-2.5 text-xs space-x-1.5"
                >
                  <ShieldCheck className="w-4 h-4" strokeWidth={1.75} />
                  <span>I Confirm &amp; Continue</span>
                </TactileButton>
              </div>
            </motion.div>
          </motion.div>
        )}
      </AnimatePresence>
    </UsRestrictionContext.Provider>
  );
}

export function useUsRestriction() {
  const context = useContext(UsRestrictionContext);
  if (!context) {
    throw new Error('useUsRestriction must be used within a UsRestrictionProvider');
  }
  return context;
}
