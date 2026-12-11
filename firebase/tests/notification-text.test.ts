// O dia e a hora que aparecem nas notificações automáticas.
//
// Diziam só "12/12". A razão escrita era não haver como saber a hora de
// Lisboa no servidor, onde o relógio está em UTC: no verão a hora sairia
// errada. O `Intl` sabe, e é isso que aqui se prova, no inverno e no verão.

import { describe, expect, it } from 'vitest';
import { describeOccurrence } from '../functions/src/lib/notifications';

describe('a data das notificações', () => {
  it('traz o dia da semana e a hora', () => {
    expect(describeOccurrence(new Date('2026-12-12T19:00:00Z'))).toBe(
      'sábado, 12/12, às 19:00',
    );
  });

  it('no verão mostra a hora de Lisboa, não a do servidor', () => {
    expect(describeOccurrence(new Date('2026-07-15T18:00:00Z'))).toBe(
      'quarta-feira, 15/07, às 19:00',
    );
  });

  it('segue o fuso do estúdio quando é outro', () => {
    expect(
      describeOccurrence(new Date('2026-12-12T19:00:00Z'), 'Atlantic/Azores'),
    ).toBe('sábado, 12/12, às 18:00');
  });
});
