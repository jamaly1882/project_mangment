import 'package:flutter_test/flutter_test.dart';

import 'package:azal/core/utils/project_execution_progress.dart';

void main() {
  group('ProjectExecutionProgress', () {
    test('يحسب متوسط نسب البنود دون جمع وحدات مختلفة', () {
      final progress = ProjectExecutionProgress.fromItems(<Map<String, dynamic>>[
        <String, dynamic>{
          'contractQuantity': 100,
          'executedQuantity': 100,
          'unit': 'م3',
        },
        <String, dynamic>{
          'contractQuantity': 10,
          'executedQuantity': 0,
          'unit': 'م2',
        },
      ]);

      // متوسط البنود = (100% + 0%) / 2، وليس 100 / 110.
      expect(progress.progress, 0.5);
      expect(progress.measurableItemCount, 2);
      expect(progress.completedItemCount, 1);
      expect(progress.itemCount, 2);
      expect(progress.items[0].progress, 1);
      expect(progress.items[1].progress, 0);
    });

    test('يستبعد البنود بلا كمية تعاقدية من المتوسط', () {
      final progress = ProjectExecutionProgress.fromItems(<Map<String, dynamic>>[
        <String, dynamic>{'contractQuantity': 0, 'executedQuantity': 5},
        <String, dynamic>{'contractQuantity': 100, 'executedQuantity': 50},
      ]);

      expect(progress.hasProgressData, isTrue);
      expect(progress.progress, 0.5);
      expect(progress.measurableItemCount, 1);
      expect(progress.itemsWithoutContractQuantity, 1);
      expect(progress.completedItemCount, 0);
    });

    test('لا تعرض نسبة بلا بيانات تعاقدية', () {
      final progress = ProjectExecutionProgress.fromItems(<Map<String, dynamic>>[
        <String, dynamic>{'contractQuantity': 0, 'executedQuantity': 5},
      ]);

      expect(progress.hasProgressData, isFalse);
      expect(progress.progress, 0);
      expect(progress.completedItemCount, 0);
    });

    test('يثبّت النسبة بين صفر ومئة ويتعامل مع القيم السالبة', () {
      final progress = ProjectExecutionProgress.fromItems(<Map<String, dynamic>>[
        <String, dynamic>{'contractQuantity': 10, 'executedQuantity': 20},
        <String, dynamic>{'contractQuantity': 10, 'executedQuantity': -5},
      ]);

      expect(progress.items[0].progress, 1);
      expect(progress.items[0].isCompleted, isTrue);
      expect(progress.items[1].progress, 0);
      expect(progress.items[1].executedQuantity, 0);
      expect(progress.progress, 0.5);
    });

    test('تقبل القيم الرقمية النصية وتحسب مشروعًا فارغًا بأمان', () {
      final progress = ProjectExecutionProgress.fromItems(<Map<String, dynamic>>[
        <String, dynamic>{'contractQuantity': '80', 'executedQuantity': '40'},
      ]);
      final empty = ProjectExecutionProgress.fromItems(
        const <Map<String, dynamic>>[],
      );

      expect(progress.progress, 0.5);
      expect(empty.hasProgressData, isFalse);
      expect(empty.itemCount, 0);
      expect(empty.progress, 0);
    });
  });
}
