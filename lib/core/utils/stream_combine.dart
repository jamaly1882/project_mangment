import 'dart:async';

// ============================================================
// دمج بثوث متعددة في بثّ مباشر واحد
// ============================================================
//
// تُستخدم لبناء «لقطة» حية من عدة مجموعات Firestore: يصدر البث
// الناتج قائمة بأحدث قيمة من كل مصدر متى تغيّر أي مصدر، ولا يصدر
// شيئًا قبل أن يصدر كل مصدر قيمته الأولى على الأقل. بهذا تتحدث
// الشاشة فور وصول كتابة من أي متصفح آخر دون تحديث يدوي، بينما
// تبقى الاستعلامات والصلاحيات نفسها في مصادر البث الأصلية.
// ============================================================

/// يدمج [sources] في بثّ يصدر أحدث قيمة من كل مصدر معًا.
Stream<List<T>> combineLatestAll<T>(List<Stream<T>> sources) {
  if (sources.isEmpty) return Stream<List<T>>.value(<T>[]);

  late StreamController<List<T>> controller;
  List<StreamSubscription<T>>? subscriptions;

  controller = StreamController<List<T>>(
    onListen: () {
      final List<T?> latest = List<T?>.filled(sources.length, null);
      final List<bool> ready = List<bool>.filled(sources.length, false);
      var readyCount = 0;

      void emitIfReady() {
        if (readyCount != sources.length || controller.isClosed) return;
        controller.add(<T>[
          for (final value in latest) value as T,
        ]);
      }

      subscriptions = <StreamSubscription<T>>[
        for (var i = 0; i < sources.length; i++)
          sources[i].listen(
            (value) {
              if (!ready[i]) {
                ready[i] = true;
                readyCount++;
              }
              latest[i] = value;
              emitIfReady();
            },
            onError: (Object error, StackTrace stackTrace) {
              if (!controller.isClosed) controller.addError(error, stackTrace);
            },
          ),
      ];
    },
    onCancel: () async {
      final List<StreamSubscription<T>> current =
          subscriptions ?? const <StreamSubscription<T>>[];
      subscriptions = null;
      for (final subscription in current) {
        await subscription.cancel();
      }
    },
  );

  return controller.stream;
}

/// دمج بثّين في سجلّ ثنائي بأحدث قيمة من كلٍّ منهما.
Stream<(A, B)> combineLatest2<A, B>(Stream<A> first, Stream<B> second) {
  return combineLatestAll<Object?>(<Stream<Object?>>[
    first,
    second,
  ]).map((values) => (values[0] as A, values[1] as B));
}

/// دمج ثلاثة بثوث في سجلّ ثلاثي بأحدث قيمة من كلٍّ منها.
Stream<(A, B, C)> combineLatest3<A, B, C>(
  Stream<A> first,
  Stream<B> second,
  Stream<C> third,
) {
  return combineLatestAll<Object?>(<Stream<Object?>>[
    first,
    second,
    third,
  ]).map((values) => (values[0] as A, values[1] as B, values[2] as C));
}
