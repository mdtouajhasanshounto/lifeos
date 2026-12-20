/// নামাজ-পরবর্তী তাসবিহ সিরিজের ক্রম ও resume হিসাব (pure logic, testযোগ্য)।
///
/// ক্রম: সুবহানাল্লাহ ৩৩ → আলহামদুলিল্লাহ ৩৩ → আল্লাহু আকবার ৩৪ →
/// আস্তাগফিরুল্লাহ ৩৩। এক ধাপ শেষ হলে পরের ধাপ নিজে থেকে শুরু হয়,
/// সব শেষ হলে series সম্পন্ন।
class PostPrayerSeriesStep {
  final String name;
  final String arabic;
  final int target;
  const PostPrayerSeriesStep(this.name, this.arabic, this.target);
}

const postPrayerSeriesSteps = <PostPrayerSeriesStep>[
  PostPrayerSeriesStep('সুবহানাল্লাহ', 'سُبْحَانَ اللَّهِ', 33),
  PostPrayerSeriesStep('আলহামদুলিল্লাহ', 'الْحَمْدُ لِلَّهِ', 33),
  PostPrayerSeriesStep('আল্লাহু আকবার', 'اللَّهُ أَكْبَرُ', 34),
  PostPrayerSeriesStep('আস্তাগফিরুল্লাহ', 'أَسْتَغْفِرُ اللَّهَ', 33),
];

/// সংরক্ষিত অবস্থা থেকে নিরাপদ resume অবস্থা।
class PostPrayerSeriesResume {
  /// কোন ধাপ থেকে শুরু হবে (0-based)।
  final int step;

  /// প্রতি ধাপের গণনা — সবসময় [postPrayerSeriesSteps]-এর সমান দৈর্ঘ্য,
  /// প্রতিটি নিজের target-এর মধ্যে clamp করা।
  final List<int> counts;

  /// আগের বার পুরো series শেষ হয়ে থাকলে (বা সব ধাপ পূর্ণ থাকলে) true —
  /// তখন নতুন করে শুরু করা উচিত, মাঝখান থেকে নয়।
  final bool alreadyComplete;

  const PostPrayerSeriesResume({
    required this.step,
    required this.counts,
    required this.alreadyComplete,
  });

  int get currentCount => counts[step];
}

/// [step]/[counts]/[done] (DeenStore.postPrayerSave থেকে) যাচাই করে
/// resume অবস্থা বানায়। পুরনো সংরক্ষণে ধাপ কম থাকলে (আগের ৩ ধাপের
/// ফ্লো) বাকিগুলো ০ ধরা হয়; পূর্ণ হয়ে যাওয়া ধাপে আটকে থাকলে
/// পরের অসম্পূর্ণ ধাপে এগিয়ে যায়।
PostPrayerSeriesResume normalizeSeriesResume({
  int? step,
  List<int>? counts,
  bool done = false,
}) {
  final fresh = List<int>.filled(postPrayerSeriesSteps.length, 0);
  if (done || counts == null) {
    return PostPrayerSeriesResume(
      step: 0,
      counts: fresh,
      alreadyComplete: done,
    );
  }
  final normalized = List<int>.generate(postPrayerSeriesSteps.length, (i) {
    final v = i < counts.length ? counts[i] : 0;
    return v.clamp(0, postPrayerSeriesSteps[i].target);
  });
  final allFull = [
    for (var i = 0; i < normalized.length; i++)
      normalized[i] >= postPrayerSeriesSteps[i].target,
  ].every((e) => e);
  if (allFull) {
    return PostPrayerSeriesResume(
      step: 0,
      counts: fresh,
      alreadyComplete: true,
    );
  }
  var s = (step ?? 0).clamp(0, postPrayerSeriesSteps.length - 1);
  // সংরক্ষিত ধাপটি পূর্ণ কিন্তু পরের ধাপ বাকি — সেখান থেকে শুরু।
  while (s < postPrayerSeriesSteps.length - 1 &&
      normalized[s] >= postPrayerSeriesSteps[s].target) {
    s++;
  }
  return PostPrayerSeriesResume(
    step: s,
    counts: normalized,
    alreadyComplete: false,
  );
}
