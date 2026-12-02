import { entryId } from '@/services/vocabulary/entry';
import { useVocabularyStore } from '@/store/vocabularyStore';
import { glossLearningKey } from './wordlensRuby';

/** Marks the Learning entry a tapped gloss stands for Mastered; false when it stands for none. */
export const masterLearningGloss = (ruby: Element, lang: string): boolean => {
  const key = glossLearningKey(ruby);
  if (!key) return false;
  const store = useVocabularyStore.getState();
  const id = entryId(lang, key);
  const entry = store.entries[id];
  if (!entry || entry.deletedAt || entry.state !== 'learning') return false;
  store.setState(id, 'mastered');
  return true;
};
