import { ATTACHMENT_EXTENSIONS } from '@shared/files/upload-limits';
import { FILE_TYPE_TOKENS } from '@shared/theme/healthyfac-preset';
import { tokensBelowContrast } from '@shared/theme/testing/palette-contrast';

describe('fileTypeColors', { tags: ['Platform'] }, () => {
  it('fileTypeColors_EveryAllowedExtension_HasOneDistinctColor', () => {
    const tokens = Object.values(FILE_TYPE_TOKENS);

    expect(Object.keys(FILE_TYPE_TOKENS).sort()).toEqual([...ATTACHMENT_EXTENSIONS].sort());
    expect(new Set(tokens).size).toBe(tokens.length);
  });

  it('fileTypeColors_WithWhiteText_PassTheContrast', () => {
    const tokens = Object.values(FILE_TYPE_TOKENS);

    const belowContrast = tokensBelowContrast(tokens);

    expect(belowContrast).toEqual([]);
  });

  it('tokensBelowContrast_WithAmber600_ReportsIt', () => {
    const belowContrast = tokensBelowContrast(['{amber.600}']);

    expect(belowContrast).toEqual(['{amber.600}']);
  });
});
