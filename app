import { useEffect, useRef, useState } from 'react';
import { View, Text, TextInput, Switch, StatusBar, Pressable, ScrollView, Modal, StyleSheet, AppState, Alert, SafeAreaView } from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import * as N from 'expo-notifications';
import DateTimePicker from '@react-native-community/datetimepicker';

const BLUE = '#1d5bff';
const LISTS = ['Входящие', 'Личное', 'Фитнес', 'Учёба', 'Желания'];
const PRIO = [['Без', '#6b7280'], ['Низкий', BLUE], ['Средний', '#d18b00'], ['Высокий', '#d92d20']];
const REP = ['Нет', 'День', 'Неделя', 'Месяц'];
const NAG = [0, 1, 5, 15];
// Пересказ идей своими словами
const IDEAS = [
  ['Маленькие действия каждый день дают большой результат.', '«Атомные привычки»'],
  ['Сделайте полезную привычку заметной и лёгкой.', '«Атомные привычки»'],
  ['Сначала занимайтесь важным, а не только срочным.', '«7 навыков…», С. Кови'],
  ['У привычки есть сигнал, действие и награда.', '«Сила привычки»'],
  ['Выделяйте время на работу без отвлечений.', '«В работу с головой»'],
  ['Не откладывайте жизнь на потом: время уходит.', 'Сенека'],
  ['Начните с версии привычки, которая занимает две минуты.', '«Атомные привычки»'],
  ['Окружение часто сильнее силы воли: настройте его под цель.', '«Атомные привычки»'],
  ['Пропустили день — не пропускайте второй.', '«Атомные привычки»'],
  ['Начинайте, ясно представляя конечный результат.', '«7 навыков…», С. Кови'],
  ['Старую привычку проще заменить новым действием, чем стереть.', '«Сила привычки»'],
  ['Одно главное дело за раз даёт больше, чем пять сразу.', '«Эссенциализм»'],
  ['Сделайте самое неприятное дело первым.', '«Съешьте лягушку», Б. Трейси'],
  ['Верьте, что способности растут от усилий.', '«Гибкое сознание», К. Дуэк'],
  ['Настойчивость на долгой дистанции важнее таланта.', '«Твёрдость характера», А. Дакворт'],
];

N.setNotificationHandler({ handleNotification: async () => ({ shouldShowBanner: true, shouldShowList: true, shouldPlaySound: true, shouldSetBadge: false }) });

const day = (d = new Date()) => d.toDateString();
const nextDue = (due, rep) => {
  const d = new Date(due);
  do {
    if (rep === 'День') d.setDate(d.getDate() + 1);
    if (rep === 'Неделя') d.setDate(d.getDate() + 7);
    if (rep === 'Месяц') d.setMonth(d.getMonth() + 1);
  } while (d <= new Date());
  return d.getTime();
};
const streak = (days) => {
  const d = new Date(); let n = 0;
  if (!days.includes(day(d))) d.setDate(d.getDate() - 1);
  while (days.includes(day(d))) { n++; d.setDate(d.getDate() - 1); }
  return n;
};

// iOS хранит максимум 64 уведомления, поэтому берём ближайшие 60
async function reschedule(tasks, sound) {
  await N.cancelAllScheduledNotificationsAsync();
  const now = Date.now(), all = [];
  tasks.filter(t => !t.done).forEach(t => {
    const step = t.nag * 60000;
    let at = t.due;
    if (at <= now) { if (!step) return; at += Math.ceil((now - at + 1) / step) * step; }
    for (let i = 0; i < (step ? 20 : 1); i++) all.push({ t, at: at + i * step });
  });
  for (const { t, at } of all.sort((a, b) => a.at - b.at).slice(0, 60)) {
    await N.scheduleNotificationAsync({
      content: { title: t.title, body: t.note || 'Пора сделать', sound, categoryIdentifier: 'task', data: { id: t.id } },
      trigger: { type: N.SchedulableTriggerInputTypes.DATE, date: new Date(at) },
    });
  }
}

let s;
const DEF = { dark: false, quotes: true, sound: true, nag: 5, snooze: 10 };

const Chip = ({ text, on, color = BLUE, onPress }) => (
  <Pressable onPress={onPress} style={[s.chip, on && { backgroundColor: color }]}>
    <Text style={[s.t, on && { color: '#fff' }]}>{text}</Text>
  </Pressable>
);

export default function App() {
  const [data, setData] = useState({ tasks: [], habits: [], lists: LISTS, set: DEF });
  const [ready, setReady] = useState(false);
  const [tab, setTab] = useState('Задачи');
  const [list, setList] = useState('Входящие');
  const [draft, setDraft] = useState(null);
  const [habit, setHabit] = useState('');
  const [menu, setMenu] = useState(false);
  const [quote, setQuote] = useState(() => Math.floor(Math.random() * IDEAS.length));
  useEffect(() => {
    let away = false;
    const sub = AppState.addEventListener('change', st => {
      if (st === 'background') away = true;
      if (st === 'active' && away) { away = false; setQuote(q => (q + 1 + Math.floor(Math.random() * (IDEAS.length - 1))) % IDEAS.length); }
    });
    return () => sub.remove();
  }, []);
  const [newList, setNewList] = useState('');
  const [date, setDate] = useState(day());
  const set = data.set, lists = data.lists;
  s = set.dark ? DARK : LIGHT;
  const opt = (k, v) => setData(d => ({ ...d, set: { ...d.set, [k]: v } }));
  const go = (t, l) => { setTab(t); if (l) setList(l); setMenu(false); };
  const addList = () => {
    const name = newList.trim();
    if (name && !lists.includes(name)) setData(d => ({ ...d, lists: [...d.lists, name] }));
    setNewList('');
  };
  const queue = useRef(Promise.resolve());
  const plan = tasks => { queue.current = queue.current.then(() => reschedule(tasks, data.set.sound)).catch(console.warn); };

  const patch = (id, change) => setData(d => ({ ...d, tasks: d.tasks.map(t => t.id === id ? { ...t, ...change } : t) }));
  const complete = id => setData(d => ({ ...d, tasks: d.tasks.map(t => t.id !== id ? t :
    t.rep === 'Нет' ? { ...t, done: !t.done } : { ...t, due: nextDue(t.due, t.rep) }) }));
  const snooze = (id, min) => patch(id, { due: Date.now() + min * 60000 });

  const response = N.useLastNotificationResponse();
  useEffect(() => {
    (async () => {
      const raw = await AsyncStorage.getItem('lockin');
      if (raw) { const o = JSON.parse(raw); setData({ lists: LISTS, ...o, set: { ...DEF, ...o.set } }); }
      setReady(true);
      await N.requestPermissionsAsync();
      await N.setNotificationCategoryAsync('task', [['done', 'Готово'], ['later', 'Отложить'], ['60', 'Отложить на час']]
        .map(([identifier, buttonTitle]) => ({ identifier, buttonTitle, options: { opensAppToForeground: true } })));
    })();
  }, []);
  useEffect(() => {
    if (!ready || !response) return;
    const id = response.notification.request.content.data.id, a = response.actionIdentifier;
    if (a === 'done') complete(id);
    if (a === 'later') snooze(id, set.snooze);
    if (a === '60') snooze(id, 60);
    N.clearLastNotificationResponse();
  }, [ready, response]);
  useEffect(() => {
    if (!ready) return;
    AsyncStorage.setItem('lockin', JSON.stringify(data));
    plan(data.tasks);
    const sub = AppState.addEventListener('change', st => st === 'active' && plan(data.tasks));
    return () => sub.remove();
  }, [data, ready]);

  const open = t => setDraft(t || { title: '', note: '', due: Date.now() + 3600000, prio: 0, list, rep: 'Нет', nag: set.nag });
  const save = () => {
    if (!draft.title.trim()) return;
    setData(d => ({ ...d, tasks: draft.id ? d.tasks.map(t => t.id === draft.id ? draft : t) : [...d.tasks, { ...draft, id: String(Date.now()) }] }));
    setDraft(null);
  };
  const remove = (key, id, close) => Alert.alert('Удалить?', '', [{ text: 'Отмена' },
    { text: 'Удалить', style: 'destructive', onPress: () => { setData(d => ({ ...d, [key]: d[key].filter(x => x.id !== id) })); close && close(); } }]);
  const addHabit = () => {
    if (!habit.trim()) return;
    setData(d => ({ ...d, habits: [...d.habits, { id: String(Date.now()), title: habit.trim(), days: [] }] }));
    setHabit('');
  };
  const toggle = id => setData(d => ({ ...d, habits: d.habits.map(h => h.id !== id ? h :
    { ...h, days: h.days.includes(day()) ? h.days.filter(x => x !== day()) : [...h.days, day()] }) }));

  const week = [...Array(7)].map((_, i) => { const d = new Date(); d.setDate(d.getDate() - ((d.getDay() + 6) % 7) + i); return d; });
  const shown = data.tasks
    .filter(t => tab === 'Сегодня' ? !t.done && (day(new Date(t.due)) === date || (date === day() && t.due < Date.now())) : tab === 'Готово' ? t.done : !t.done && t.list === list)
    .sort((a, b) => a.due - b.due);
  const idea = IDEAS[quote];

  return (
    <SafeAreaView style={s.screen}>
      <StatusBar barStyle={set.dark ? 'light-content' : 'dark-content'} />
      <ScrollView contentContainerStyle={s.body} keyboardShouldPersistTaps="handled">
        <Pressable onPress={() => setMenu(true)} hitSlop={10}><Text style={s.burger}>☰</Text></Pressable>
        <Text style={s.h1}>{tab === 'Задачи' ? list : tab}</Text>
        {set.quotes && tab !== 'Настройки' && <View style={s.quote}><Text style={s.qt}>{idea[0]}</Text><Text style={s.qs}>Идея: {idea[1]}</Text></View>}
        {tab === 'Сегодня' && <View style={s.week}>{week.map((d, i) => (
          <Pressable key={i} onPress={() => setDate(day(d))} style={[s.day, day(d) === date && { backgroundColor: BLUE }]}>
            <Text style={[s.sub, day(d) === date && { color: '#fff' }]}>{['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'][i]}</Text>
            <Text style={[s.title, day(d) === date && { color: '#fff' }]}>{d.getDate()}</Text>
          </Pressable>))}</View>}
        {(tab === 'Задачи' || tab === 'Сегодня' || tab === 'Готово') && !shown.length && <Text style={s.empty}>Здесь пусто. Самое время взяться за следующую цель.</Text>}
        {tab === 'Настройки' && <>
          {[['dark', 'Тёмная тема'], ['quotes', 'Цитаты'], ['sound', 'Звук уведомлений']].map(([k, n]) => (
            <View key={k} style={[s.card, { justifyContent: 'space-between' }]}><Text style={s.title}>{n}</Text>
              <Switch value={set[k]} onValueChange={v => opt(k, v)} trackColor={{ true: BLUE }} /></View>))}
          <Text style={s.t}>Повторять напоминание по умолчанию</Text>
          <View style={s.wrap}>{NAG.map(n => <Chip key={n} text={n ? n + ' мин' : 'Выкл'} on={set.nag === n} onPress={() => opt('nag', n)} />)}</View>
          <Text style={s.t}>Кнопка «Отложить» на</Text>
          <View style={s.wrap}>{[5, 10, 30, 120].map(n => <Chip key={n} text={n + ' мин'} on={set.snooze === n} onPress={() => opt('snooze', n)} />)}</View>
        </>}
        {tab !== 'Привычки' && tab !== 'Настройки' && shown.map(t => (
          <View key={t.id} style={s.card}>
            <Pressable onPress={() => complete(t.id)} hitSlop={10}><Text style={[s.circle, { color: PRIO[t.prio][1] }]}>{t.done ? '●' : '○'}</Text></Pressable>
            <Pressable style={{ flex: 1 }} onPress={() => open(t)}>
              <Text style={s.title}>{t.title}</Text>
              <Text style={[s.sub, !t.done && t.due < Date.now() && { color: '#e5484d' }]}>
                {new Date(t.due).toLocaleString('ru-RU', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })}
              </Text>
            </Pressable>
          </View>
        ))}
        {tab === 'Привычки' && <>
          <TextInput placeholderTextColor="#8b93a5" style={s.input} placeholder="Новая привычка" value={habit} onChangeText={setHabit} onSubmitEditing={addHabit} />
          {data.habits.map(h => (
            <Pressable key={h.id} style={s.card} onPress={() => toggle(h.id)} onLongPress={() => remove('habits', h.id)}>
              <Text style={[s.circle, { color: BLUE }]}>{h.days.includes(day()) ? '●' : '○'}</Text>
              <View><Text style={s.title}>{h.title}</Text><Text style={s.sub}>Серия, дней: {streak(h.days)}</Text></View>
            </Pressable>
          ))}
        </>}
      </ScrollView>
      {(tab === 'Задачи' || tab === 'Сегодня') && <Pressable style={s.plus} onPress={() => open()}><Text style={s.plusText}>+</Text></Pressable>}
      <View style={s.tabs}>{[['Задачи', '☑︎'], ['Сегодня', '▦'], ['Привычки', '◷'], ['Настройки', '⚙︎']].map(([x, icon]) => (
        <Pressable key={x} onPress={() => setTab(x)} style={s.tab}>
          <Text style={[s.icon, x === tab && { color: BLUE }]}>{icon}</Text>
          <Text style={[s.small, x === tab && { color: BLUE }]}>{x}</Text>
        </Pressable>))}</View>

      <Modal visible={menu} transparent animationType="fade" onRequestClose={() => setMenu(false)}>
        <View style={{ flex: 1, flexDirection: 'row' }}>
          <SafeAreaView style={s.drawer}><ScrollView contentContainerStyle={{ padding: 16, gap: 8 }} keyboardShouldPersistTaps="handled">
            <Text style={s.h1}>LOCK IN</Text>
            <Chip text="Сегодня" onPress={() => go('Сегодня')} />
            <Chip text="Готово" onPress={() => go('Готово')} />
            <Text style={s.sub}>Списки</Text>
            {lists.map(l => <Chip key={l} text={l + '  ' + data.tasks.filter(t => !t.done && t.list === l).length} on={l === list} onPress={() => go('Задачи', l)} />)}
            <TextInput placeholderTextColor="#8b93a5" style={s.input} placeholder="+ Новый список" value={newList} onChangeText={setNewList} onSubmitEditing={addList} />
          </ScrollView></SafeAreaView>
          <Pressable style={{ flex: 1, backgroundColor: '#0008' }} onPress={() => setMenu(false)} />
        </View>
      </Modal>

      <Modal visible={!!draft} animationType="slide" presentationStyle="pageSheet" onRequestClose={() => setDraft(null)}>
        {draft && <ScrollView style={s.screen} contentContainerStyle={s.body} keyboardShouldPersistTaps="handled">
          <TextInput placeholderTextColor="#8b93a5" style={s.input} autoFocus placeholder="Что хотите сделать?" value={draft.title} onChangeText={title => setDraft({ ...draft, title })} />
          <TextInput placeholderTextColor="#8b93a5" style={s.input} placeholder="Описание" value={draft.note} onChangeText={note => setDraft({ ...draft, note })} />
          <DateTimePicker value={new Date(draft.due)} mode="datetime" display="spinner" locale="ru-RU" themeVariant={set.dark ? 'dark' : 'light'}
            onChange={(e, d) => d && setDraft({ ...draft, due: d.getTime() })} />
          <Text style={s.t}>Приоритет</Text>
          <View style={s.wrap}>{PRIO.map(([p, c], i) => <Chip key={p} text={p} color={c} on={draft.prio === i} onPress={() => setDraft({ ...draft, prio: i })} />)}</View>
          <Text style={s.t}>Список</Text>
          <View style={s.wrap}>{lists.map(l => <Chip key={l} text={l} on={draft.list === l} onPress={() => setDraft({ ...draft, list: l })} />)}</View>
          <Text style={s.t}>Повтор</Text>
          <View style={s.wrap}>{REP.map(r => <Chip key={r} text={r} on={draft.rep === r} onPress={() => setDraft({ ...draft, rep: r })} />)}</View>
          <Text style={s.t}>Напоминать, пока не выполнено</Text>
          <View style={s.wrap}>{NAG.map(n => <Chip key={n} text={n ? n + ' мин' : 'Выкл'} on={draft.nag === n} onPress={() => setDraft({ ...draft, nag: n })} />)}</View>
          <View style={s.wrap}>
            <Chip text="Сохранить" on onPress={save} />
            <Chip text="Отмена" onPress={() => setDraft(null)} />
            {draft.id && <Chip text="Удалить" onPress={() => remove('tasks', draft.id, () => setDraft(null))} />}
          </View>
        </ScrollView>}
      </Modal>
    </SafeAreaView>
  );
}

const make = (bg, box, fg, dim) => StyleSheet.create({
  screen: { flex: 1, backgroundColor: bg },
  body: { padding: 20, gap: 12, paddingBottom: 100 },
  h1: { fontSize: 32, fontWeight: '800', color: fg },
  quote: { backgroundColor: BLUE, borderRadius: 18, padding: 16 },
  qt: { color: '#fff', fontSize: 17 }, qs: { color: '#fff', marginTop: 8, fontSize: 13 },
  wrap: { flexDirection: 'row', flexWrap: 'wrap', gap: 8 },
  chip: { backgroundColor: box, borderRadius: 12, paddingVertical: 12, paddingHorizontal: 14 },
  card: { backgroundColor: box, borderRadius: 14, padding: 14, flexDirection: 'row', gap: 12, alignItems: 'center' },
  circle: { fontSize: 28 }, title: { fontSize: 17, color: fg },
  input: { backgroundColor: box, borderRadius: 12, padding: 14, fontSize: 17, color: fg },
  plus: { position: 'absolute', right: 20, bottom: 100, width: 64, height: 64, borderRadius: 32, backgroundColor: BLUE, alignItems: 'center', justifyContent: 'center' },
  plusText: { color: '#fff', fontSize: 32 },
  tabs: { flexDirection: 'row', backgroundColor: box, paddingVertical: 6 },
  t: { color: fg }, sub: { color: dim }, burger: { fontSize: 28, color: fg },
  week: { flexDirection: 'row', justifyContent: 'space-between' }, day: { alignItems: 'center', padding: 9, borderRadius: 22 },
  tab: { flex: 1, alignItems: 'center' }, icon: { fontSize: 24, color: dim }, small: { fontSize: 11, color: dim },
  empty: { color: dim, textAlign: 'center', marginTop: 40, fontSize: 16 },
  drawer: { width: '78%', backgroundColor: bg },
});
const LIGHT = make('#eef3ff', '#fff', '#14161a', '#5b616e');
const DARK = make('#000', '#1c1e24', '#fff', '#9aa1b1');
