// @vitest-environment happy-dom
import { describe, it, expect, beforeEach } from 'vitest';
import { masterLearningGloss } from '@/app/reader/utils/wordlensMaster';
import { useVocabularyStore } from '@/store/vocabularyStore';
import type { VocabularyState } from '@/services/vocabulary/types';

const gloss = (learningKey?: string) => {
  const ruby = document.createElement('ruby');
  ruby.className = 'wl-gloss';
  if (learningKey) ruby.setAttribute('data-wl-learning', learningKey);
  ruby.append('ran');
  return ruby;
};
const mark = (word: string, state: VocabularyState) => {
  const store = useVocabularyStore.getState();
  store.setState(store.ensureEntry(word, 'en'), state);
};
const stateOf = (id: string) => useVocabularyStore.getState().entries[id]?.state;

beforeEach(() => useVocabularyStore.setState({ entries: {}, loaded: false, version: 0 }));

describe('masterLearningGloss', () => {
  it('marks the Learning entry a tapped hint stands for Mastered', () => {
    mark('running', 'learning');
    expect(masterLearningGloss(gloss('running'), 'en')).toBe(true);
    expect(stateOf('en:running')).toBe('mastered');
  });

  it('leaves a pack-only hint to the dictionary', () => {
    expect(masterLearningGloss(gloss(), 'en')).toBe(false);
    expect(useVocabularyStore.getState().entries).toEqual({});
  });

  it('leaves a hint whose entry is no longer Learning to the dictionary', () => {
    mark('running', 'none');
    expect(masterLearningGloss(gloss('running'), 'en')).toBe(false);
    expect(stateOf('en:running')).toBe('none');
  });

  it('looks the entry up in the book language', () => {
    mark('running', 'learning');
    expect(masterLearningGloss(gloss('running'), 'de')).toBe(false);
    expect(stateOf('en:running')).toBe('learning');
  });
});
