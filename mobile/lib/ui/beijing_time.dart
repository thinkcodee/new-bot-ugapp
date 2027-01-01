String beijingTimeFromMilliseconds(int milliseconds) =>
    DateTime.fromMillisecondsSinceEpoch(
      milliseconds,
      isUtc: true,
    ).add(const Duration(hours: 8)).toString().substring(0, 16);
