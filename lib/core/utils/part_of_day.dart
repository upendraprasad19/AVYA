/// "Morning", "Afternoon" or "Evening": the one rule of every greeting.
String partOfDayWord(int hour) => hour < 12
    ? 'Morning'
    : hour < 17
    ? 'Afternoon'
    : 'Evening';
