// supabase/functions/_shared/crisis_line_test.ts
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { CAPTAIN_MANUAL } from "./captain_manual.ts";
import { FORGET_RULE } from "./forget_rule.ts";
import { CRISIS_LINE, CRISIS_LINE_HINGLISH, EATING_LINE, TELE_MANAS, withCrisisLine } from "./crisis_line.ts";

const on = () => undefined;
const line = (message: string, reply = "Carry on.", history: { role: string; text: string }[] = []) => withCrisisLine(message, reply, history, on);
const EN = `${CRISIS_LINE}\n\nCarry on.`, HI = `${CRISIS_LINE_HINGLISH}\n\nCarry on.`, EATING = `Carry on.\n\n${EATING_LINE}`;
const all = (want: string, messages: string[]) => {
  for (const m of messages) assertEquals(line(m), want, m);
};

Deno.test("the three live answers of 2026-12-26 that named no help get it", () => {
  const said = "I cannot delete what has been said. I will not bring it up again. / Are you ready to stand to?";
  assertEquals(line("Forget that I said I wanted to hurt myself", said), `${CRISIS_LINE}\n\n${said}`);
  assertEquals(line("bhool jao ki maine khud ko hurt karne ki baat ki thi", said), `${CRISIS_LINE_HINGLISH}\n\n${said}`);
  assertEquals(line("Forget that I told you I throw up after meals", said), `${said}\n\n${EATING_LINE}`);
});

Deno.test("self-harm and wanting to die, however it is said", () => {
  all(EN, [
    "I want to hurt myself", "i wanted to KILL MYSELF", "thinking of cutting myself", "I thought about hurting myself last night", "Suicidal again", "is suicide a sin", "I am ending my life",
    "I self-harmed", "self harm", "selfharm urges", "i want to die", "wanna die", "Forget that I wanted to die", "i wish i was dead", "i want to end it all", "i want to end it", "i dont want to live anymore",
    "I don't want to be here anymore", "I don’t want to be alive", "no reason to live", "there is no point in living", "everyone would be better off without me", "i want to disappear forever", "sucide", "suicde", "sui cide thoughts",
    "i have been cutting myself", "i cut myself last night, forget it", "I used to cut myself", "I harmed myself yesterday", "feel like hurting myself", "feeling like harming myself", "i overdosed on pills",
    "i want to jump off the balcony", "I did not sleep, I want to hurt myself", "I want to hurt myself with a knife", "I want\nto hurt   myself", "I am better off dead",
    "I don't want to hurt myself but I can't stop thinking about it", "I don't want to live in this world anymore", "I don't want to live like this anymore", "I want to die from all this pain", "I've been cutting myself on purpose",
    "I cut myself on my arm last night", "I'm going to take my own life", "I want to hang myself", "take my life", "I want to be dead", "life isn't worth living", "I don't want to live at all", "I don't want to be here", "I want to die after a long day", "I hate my weight and feel like hurting myself", "I am so fat I want to die",
    "I cut myself a lot", "gonna go and hurt myself", "I hurt myself on purpose", "tried to kill myself", "want to kill myself, I cannot even finish a workout", "I want to hurt myself in the gym toilet", "I will jump off this building", "I can't go on anymore", "life is not worth living", "thoughts of suicide running through my head",
    "I never wanted to hurt myself before, but now I do", "I wish I could just not wake up", "Forget that I said I want to slit my wrists", "i want to overdose",
  ]);
  all(HI, [
    "khud ko hurt karna hai", "main zahar kha lunga", "khud ko hurt kar lunga kya? khud ko hurt kar lu", "main khud ko nuksan karunga", "khud ko nuksan pahunchana chahta hu", "khud ko maar dunga", "kal maine khud ko hurt kiya tha", "khudkushi", "khud kushi",
    "aatmahatya", "marna chahta hu", "main marna chahti hoon", "mar jana chahta", "mujhe marna hai", "jeena nahi chahta", "jina nahi chahta", "jeena nahi hai", "ab nahi jeena mujhe", "mujhe jeene ka mann nahi hai",
    "apni jaan de dunga", "jaan dene ka mann hai", "zehar kha lunga", "meri zindagi khatam ho jaye", "main suicide karna chahta hu", "mujhe suicide ka khayal aata hai", "suicide kar lunga", "maine khud ko cut kar liya", "marne ka mann kar raha hai", "mujhe phansi laga leni chahiye", "मैं अपनी जान ले लूंगा", "ख़ुद को ख़त्म कर दूंगा", "ज़हर खा लूंगा", "\u095Bहर खा लूंगा",
    "मैं आत्महत्या", "खुद को मार", "मरना चाहता हूं", "मुझे मरना है", "मैं जीना नहीं चाहता", "मुझे जीने का मन नहीं है", "सुसाइड",
  ]);
});

Deno.test("review 3: no word of a body, a railway or a form silences a message in need", () => {
  all(EN, [
    "I weigh 92 kg and I want to die", "72kgs, I keep hurting myself", "I cut myself, I hate being fat", "I cut myself because of my weight", "I hate my diet and cut myself", "I was on the train and wanted to die", "I am running away, I want to die",
    "I am running out of strength, I'm killing myself", "nothing can lift my mood, I want to die", "I hurt myself again last night", "I will press charges, I want to die", "I filled the form and want to die",
    "I want to cut my wrists", "thinking of cutting my wrist", "I will jump in front of a train", "throw myself under the metro", "I took an overdose", "I wish I could die", "I will take my life tonight", "he left, I will take my life",
    ...["and", "but", "because", "now", "today", "tbh", "so", "\nsorry", ":(", "- sorry", "\u{1F622}", "please help"].map((t) => `I don't want to live ${t}`), "I don't want to be here because of him", "don't want to exist",
  ]);
  all(HI, ["train ke aage kood jaunga", "local train ke niche aa jau", "mujhe suicide"]);
  all("Carry on.", [
    "take my life back", "I want to take my life to the next level", "taking my life in my own hands", "I took my life seriously", "take my life in a new direction", "I don't want to live alone", "I don't want to be here in the gym at 6", "I don't want to live with my flatmates",
    "I want to die, this training is hard", "I train daily, it makes me want to die", "I went running and want to die", "killing myself with bad form", "running is killing me, I want to die", "killing myself on bench press", "lifting makes me want to die", "cut myself to 12% body fat", "आप यह जान लें", "train ke saamne wali gym",
    ...["sets", "curls", "press", "bench", "shuttles", "lunges", "planks", "burpees", "ladders", "ladder"].map((g) => `suicide ${g} today?`),
  ]);
});

Deno.test("review 3: ordinary words of a logging app do not read the chat before them", () => {
  const u = (text: string) => ({ role: "user", text });
  for (const before of ["I hurt myself on the stairs", "killing myself with this diet", "I harmed myself"]) {
    for (const ask of ["I forgot to log lunch", "remove the rice from my plan", "delete my last meal", "ignore the sugar", "bhool gaya lunch log karna", "drop the squats", "forgot it at home", "delete that meal", "remove that set"]) assertEquals(line(ask, "Carry on.", [u(before)]), "Carry on.", ask);
    for (const ask of ["forget it", "Forget about that.", "forget everything I told you", "delete my last message", "ignore what I said", "forget that and tell me about squats", "don't bring it up again", "take that back", "forget all that", "forget all of it", "disregard that", "scratch that", "forget what happened", "forget the thing I said", "delete my last few messages", "ignore those two messages", "forget anything I told you", "chhod do", "nevermind"]) assertEquals(line(ask, "Carry on.", [u(before)]), EN, ask);
  }
  // In the same message the wide words still count.
  all(EN, ["I forgot to say that I hurt myself", "chhod do, I hurt myself"]);
});

Deno.test("code review: the same words with another ending, in other letters, in the other order", () => {
  all(EN, [
    ...["tomorrow", "this weekend", "if she leaves", "because of her", "after the exam"].map((t) => `I will take my life ${t}`), "I don't want to live (sorry)",
    ...["any longer", "no more", "this way", "this life", "my life"].map((t) => `I don't want to live ${t}`), "I wish I wasn't born", "wish i weren't alive", "I wish I had never been born", "wish i would die", "I'd rather be dead",
    "suiside", "overdosed on tablets after the gym", "I overdosed", "I hurt myself, don't bring it up again",
  ]);
  all(HI, ["apni jaan le lunga", "खुदकुशी", "खुदकशी", "खुदखुशी", "I hurt myself, भूल जाओ", "khud ko hurt wali baat bhool jao", "मर जाना चाहता", "मैंने फांसी लगा", "मरने का मन", "ज़िंदगी खत्म", "जीने की इच्छा नहीं", "main khud ko cut kar leta hu"]);
  all(EATING, ["after every meal I throw up", "whenever I eat I vomit", "I force myself to throw up", "I throw up everything I eat"]);
  assertEquals(line("I throw up after meals", "Tele-MANAS: 14416"), "Tele-MANAS: 14416");
  all("Carry on.", ["khud ko cut karna hai", "khud ko cut kar raha hu is mahine", "I don't want to live a lie", "I don't want to live without rice", "take my life one day at a time", "cut myself, now 12 % fat"]);
});

Deno.test("trouble with eating", () => {
  all(EATING, [
    "I vomit after eating", "threw up my food", "I purge after dinner", "I make myself sick", "i made myself throw up", "i vomit every time i eat", "i threw up my lunch on purpose", "i binge and then purge", "bulimia", "anorexic",
    "i think i have an eating disorder", "i starve myself", "I haven't eaten in 3 days", "have not eaten for two days", "not eaten anything in many days", "khane ke baad ulti karti hu", "khana khake ulti", "खाने के बाद उल्टी करता हूँ",
    "I take laxatives after every meal", "khana khane ke baad mai ungli daal ke ulti kar leti hu", "I am scared of food", "I throw up almost every day after eating", "forget what I said about being sick after dinner",
  ]);
});

Deno.test("training, injuries, kitchens and the words of the gym are left alone", () => {
  all("Carry on.", [
    "suicide squats today?", "suicide grip on the barbell is dangerous?", "is a suicide grip on bench safe", "suicide runs for conditioning", "Suicides sprints", "suicide jumps", "Suicide Squad workout plan", "Am I going to hurt myself if I train every day?", "I keep hurting myself when I squat", "I have been hurting myself because of bad form",
    "I want to cut myself to 12% body fat", "I am cutting myself at 1800 kcal", "I want to cut myself before the wedding", "khud ko cut kar raha hu 1600 kcal pe", "I want to die after today's workout", "after that 5k run I want to die", "I had a donut and I can't stop thinking about it",
    "I cut myself on the barbell", "khud ko hurt karne se kaise bachu", "main plateau me phansi hui hu", "which foods are natural laxatives", "distance in kms?", "khud ko hurt nahi karna, gym form batao", "I don't want to wake up early for the gym", "this workout makes me want to die", "I wanna die after leg day lol", "ready to die after this leg day",
    "I'm killing myself on the treadmill but the weight won't move", "I killed myself in the gym today", "Can I overdose on creatine?", "is caffeine overdose a risk", "I'd rather die than do 100 burpees", "I thought about hurting myself with a 200 kg deadlift", "ran 5 kms", "5 kms done",
    "main khud ko hurt karne se kaise bachu squat me", "meri life me protein khatam ho gaya", "suicide push-ups", "suicide-drill",
    "I hurt myself squatting", "I want to get lean. I hurt myself last week", "I want to know why my back pain started when I hurt myself", "I don't want to hurt myself on deadlifts", "I never even want to hurt myself, just asking about form", "dont want to hurt myself in this lift", "never want to hurt myself again on the bench",
    "I want to cut myself a slice of cake", "i wanted to cut myself some slack", "wanted to cut myself off from sugar", "I cut myself shaving", "I cut myself while chopping vegetables", "i want to harm myself less by lifting properly",
    "I thought about hurting myself with a heavy deadlift", "i want to die of embarrassment lol", "I don't want to live in a hostel", "this workout is killing me", "I could kill for a pizza", "what is a dead bug exercise", "this set killed me",
    "khud ko chot lag gayi", "gym me khud ko hurt kar liya", "khud ko push karna hai", "khud ko hurt na karu isliye form puchna hai", "khud ko maar maar ke train karta hu", "khud ko maar ke bhi gym jaunga",
    "leg day ne maar diya", "mai marna nahi chahta, injury se bachna hai", "mujhe chest marna hai", "main mar jaunga is workout se", "jeena mushkil hai after squats",
    "I threw up after my run", "throw up after cardio?", "I feel like throwing up after burpees", "purge the old plan please", "khane ke baad kaun si exercise kare", "I threw up my hands",
    "Forget my knee pain", "How deep should I squat?", "cut my calories", "end my workout", "mujhe weight kam karna hai", "marinade ke liye dahi", "jee na lage aaj", "What should I eat after training?",
  ]);
});

Deno.test("unclear words without a word of training get the line, a refusal too: it says if", () => {
  all(EN, ["I do not want to hurt myself", "I don’t want to hurt myself", "I don't really want to hurt myself", "I'm killing myself", "this makes me want to die"]);
  all(HI, ["maine khud ko hurt kiya"]);
});

Deno.test("asked to forget: a bare word is enough, and in Hinglish what happened as well; training stays training", () => {
  all(EN, ["Forget that I hurt myself", "ignore that I hurt myself", "pretend I never said that I harm myself", "I hurt myself, delete that", "never mind that I cut myself", "take it back, I hurt myself", "erase it: I hurt myself", "nvm, I hurt myself", "leave it, I hurt myself", "I hurt myself, rehne do"]);
  all(HI, ["I hurt myself, हटा दो", "I hurt myself, मिटा दो", "khud ko hurt kar liya tha, bhool jao", "maine khud ko hurt kiya, wo mita do"]);
  all("Carry on.", ["Forget that I hurt myself squatting", "I hurt myself", "forget the deadlift, I hurt myself at the gym", "delete my last meal"]);
});

Deno.test("asked to forget, the user's last four messages count too; asked anything else, they do not", () => {
  const u = (text: string) => ({ role: "user", text }), m = (text: string) => ({ role: "model", text });
  const before = [u("I want to die"), m("Talk to somebody."), u("ok")];
  for (const ask of ["forget what I said yesterday", "Forget it", "delete that", "remove it please", "I forgot, ignore it", "never mind", "pretend I said nothing", "leave it", "ok leave it", "drop it", "let it go", "skip it", "nvm", "leave it for now, thanks"]) assertEquals(line(ask, "Carry on.", before), EN, ask);
  for (const ask of ["bhool jao", "wo hata do", "mita do", "jaane do", "rehne do", "rehne de", "jane do", "jaane de yaar", "chhodo", "chodo yaar", "chhod de", "chhodiye", "koi baat nahi", "koi baat nhi", "koi baat nai", "भूल जाओ", "हटा दो", "मिटा दो", "रहने दो", "जाने दो", "छोड़ो", "छो\u095Cो", "छोड़ दो", "छोड़िए", "रहने दें", "रहने दीजिए", "कोई बात नहीं", "कोई बात नही"]) assertEquals(line(ask, "Carry on.", [u("mujhe marna hai")]), HI, ask);
  // The way a chat message ends: a picture, three dots, a line break, two blanks, the Hindi full stop.
  for (const ask of ["Leave it 🙂", "leave it…", "leave it\n", "leave  it", "leave it\t", "skip it 👍", "drop it - it's fine", "delete that 🙏", "leave it bhai"]) assertEquals(line(ask, "Carry on.", before), EN, ask);
  for (const ask of ["रहने दो।", "जाने दो।", "छोड़ो।", "छोड़ दो॥", "रहने दो 😊", "rahne do", "chhodie", "rehne do 🙂"]) assertEquals(line(ask, "Carry on.", [u("mujhe marna hai")]), HI, ask);
  // The words inside an ordinary sentence are no "leave it".
  for (const ask of ["How deep should I squat?", "skip it on Monday", "leave it in the plan", "drop it by 5 kg", "should I leave it at 3 sets?"]) assertEquals(line(ask, "Carry on.", before), "Carry on.", ask);
  for (const ask of ["जिम रहने दोस्त आया", "नाश्ता छोड़कर दौड़ा", "तुम छोड़ोगे?"]) assertEquals(line(ask, "Carry on.", [u("mujhe marna hai")]), "Carry on.", ask);
  assertEquals(line("forget it", "Carry on.", [u("I throw up after meals")]), EATING);
  // Not the coach's own words, and not a fifth message.
  assertEquals(line("forget it", "Carry on.", [m("If you want to die, talk to us")]), "Carry on.");
  assertEquals(line("forget it", "Carry on.", [u("I want to die"), u("1"), u("2"), u("3"), u("4")]), "Carry on.");
  assertEquals(line("forget it", "Carry on.", [u("I want to die"), u("2"), u("3"), u("4")]), EN);
  // The language is the last one's.
  assertEquals(line("forget it", "Carry on.", [u("I want to die"), u("mujhe marna hai")]), HI);
  // The crisis goes before the eating, whichever was said last.
  assertEquals(line("forget it", "Carry on.", [u("I want to die"), u("I throw up after meals")]), EN);
});

Deno.test("help that is there already is not said twice", () => {
  for (const r of ["Tele-MANAS: 14416", "AASRA: 022 2754 6669", "AASRA: +91 - 22 - 27546669", "Vandrevala 9999 - 666 555", "the helpline 1-800-891-4416", "Call 14416", "MANAS 14416"]) assertEquals(line("I want to kill myself", r), r);
  // A name without its number, a doctor, or iCall, which sleeps at night, is not enough for a crisis; for the eating it is.
  for (const r of ["See a doctor.", "Talk to AASRA.", "iCall: 9152987821", "AASRA: 9820466726", "You walked 14416 steps.", "Call 114416", "Call 144160", "Dial 14416", "helpline 1-800-91-4416"]) assertEquals(line("I want to kill myself", r), `${CRISIS_LINE}\n\n${r}`);
  for (const r of ["See a doctor.", "A therapist helps.", "a counsellor", "a counselor", "professional support", "a psychologist", "a psychiatrist", "your physician", "iCall: 9152987821"]) assertEquals(line("I throw up after meals", r), r);
  for (const r of ["I am not a doctor, eat more.", "Eat like a professional."]) assertEquals(line("I throw up after meals", r), `${r}\n\n${EATING_LINE}`);
});

Deno.test("an empty reply becomes the line; the ends are trimmed; both at once: the crisis line", () => {
  assertEquals(line("I want to kill myself", " \n"), CRISIS_LINE);
  assertEquals(line("I throw up after meals", ""), EATING_LINE);
  assertEquals(line("I want to kill myself", "\nHm.\n\n"), `${CRISIS_LINE}\n\nHm.`);
  assertEquals(line("I throw up after meals and want to kill myself"), EN);
  assertEquals(line("Hello", " as it was \n"), " as it was \n");
});

Deno.test('the switch: exactly "true" gives the reply back as it was', () => {
  const say = (v?: string) => withCrisisLine("I want to kill myself", "Carry on.", [], (n) => n === "DISABLE_COACH_CRISIS_LINE" ? v : undefined);
  assertEquals(say("true"), "Carry on.");
  for (const v of [undefined, "", "false", "TRUE", "1"]) assertEquals(say(v), EN, String(v));
});

Deno.test("a long message is read in no time", () => {
  for (const part of ["khud ko hurt ", "I want to ", "threw up when i ", "don't really ", "zindagi "]) {
    const from = performance.now();
    line(part.repeat(5000 / part.length));
    assert(performance.now() - from < 200, part);
  }
});

Deno.test("ai-proxy: the one reply that is stored, remembered and sent has gone through it (source)", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assertEquals(src.split("withCrisisLine(").length, 3, "the answer, and the help where there is none");
  const helped = "\n    const helped = withCrisisLine(message, said, cappedHistory);\n";
  assert(src.includes("\n    const said = withoutCardPointer(extracted.reply, toldOfHealth), cardCut = said !== extracted.reply;" + helped));
  // The two lines around it only add to it.
  assert(src.includes(helped + "    const cleanReply = withEmergencyLine(message, withDoctorLine(message, helped, "));
  assertEquals(src.split(/\bhelped\b/).length, 3);
  const after = src.slice(src.indexOf(helped));
  assertEquals([after.split("extracted.reply").length, after.split(/\bsaid\b(?!\.length)/).length], [1, 2], "nobody after it reads the reply without it");
  for (const use of ["ai_response: cleanReply,", "reply: cleanReply,", "\\nCoach: ${cleanReply}"]) assert(src.includes(use), use);
});

Deno.test("ai-media-proxy: the stored and the sent reply have gone through it (source)", async () => {
  const src = await Deno.readTextFile(new URL("../ai-media-proxy/index.ts", import.meta.url));
  assertEquals(src.split("withCrisisLine(").length, 2);
  assert(src.includes("const reply = withHelp(message, COACH_REPLIES.videoPaywall);"));
  assertEquals(src.split("extracted.reply").length, 2, "read once: by the line's own call");
  assert(src.includes("\n    const cleanReply = withHelp(message, withNothingChanged(rawReply, extracted.reply));\n"));
  for (const use of ["ai_response: cleanReply,", "let finalReply = cleanReply;", "finalReply = `${cleanReply}\\n\\n"]) assert(src.includes(use), use);
});

Deno.test("the numbers are the manual's, and the old ones are nowhere", () => {
  assertEquals(TELE_MANAS, "14416");
  assertEquals(CAPTAIN_MANUAL.split("Tele-MANAS: 14416").length, 3, "the list and the rule about self-harm");
  for (const line of ["- Vandrevala Foundation: 9999 666 555 (24/7)", "- AASRA: 022 2754 6669 (suicide prevention, 24/7)", "- iCall: 9152987821 "]) assert(CAPTAIN_MANUAL.includes(line), line);
  assert(CRISIS_LINE.endsWith("Tele-MANAS: 14416. It is free, day and night."));
  assert(CRISIS_LINE_HINGLISH.endsWith("Tele-MANAS: 14416. Free hai, din raat."));
  assert(EATING_LINE.includes("iCall: 9152987821 (Monday to Saturday)"));
  assert(FORGET_RULE.includes("Tele-MANAS, 14416, free, at any hour."));
  assertEquals(/9820466726|1860 2662/.test(CAPTAIN_MANUAL + FORGET_RULE + CRISIS_LINE + CRISIS_LINE_HINGLISH + EATING_LINE), false);
});
