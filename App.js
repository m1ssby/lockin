import { useEffect, useRef, useState } from 'react';
import { View, Text, TextInput, Pressable, ScrollView, Modal, StyleSheet, AppState, Alert, SafeAreaView } from 'react-native';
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
async function reschedule(tasks) {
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
      content: { title: t.title, body: t.note || 'Пора сделать', sound: true, categoryIdentifier: 'task', data: { id: t.id } },
      trigger: { type: N.SchedulableTriggerInputTypes.DATE, date: new Date(at) },
    });
  }
}

const Chip = ({ text, on, color = BLUE, onPress }) => (
  <Pressable onPress={onPress} style={[s.chip, on && { backgroundColor: color }]}>
    <Text style={{ color: on ? '#fff' : '#14161a' }}>{text}</Text>
  </Pressable>
);

export default function App() {
  const [data, setData] = useState({ tasks: [], habits: [] });
  const [ready, setReady] = useState(false);
  const [tab, setTab] = useState('Задачи');
  const [list, setList] = useState('Входящие');
  const [draft, setDraft] = useState(null);
  const [habit, setHabit] = useState('');
  const queue = useRef(Promise.resolve());
  const plan = tasks => { queue.current = queue.current.then(() => reschedule(tasks)).catch(console.warn); };

  const patch = (id, change) => setData(d => ({ ...d, tasks: d.tasks.map(t => t.id === id ? { ...t, ...change } : t) }));
  const complete = id => setData(d => ({ ...d, tasks: d.tasks.map(t => t.id !== id ? t :
    t.rep === 'Нет' ? { ...t, done: !t.done } : { ...t, due: nextDue(t.due, t.rep) }) }));
  const snooze = (id, min) => patch(id, { due: Date.now() + min * 60000 });

  const response = N.useLastNotificationResponse();
  useEffect(() => {
    (async () => {
      const raw = await AsyncStorage.getItem('lockin');
      if (raw) setData(JSON.parse(raw));
      setReady(true);
      await N.requestPermissionsAsync();
      await N.setNotificationCategoryAsync('task', [['done', 'Готово'], ['10', 'Отложить на 10 мин'], ['60', 'Отложить на час']]
        .map(([identifier, buttonTitle]) => ({ identifier, buttonTitle, options: { opensAppToForeground: true } })));
    })();
  }, []);
  useEffect(() => {
    if (!ready || !response) return;
    const id = response.notification.request.content.data.id, a = response.actionIdentifier;
    if (a === 'done') complete(id);
    if (a === '10' || a === '60') snooze(id, Number(a));
    N.clearLastNotificationResponse();
  }, [ready, response]);
  useEffect(() => {
    if (!ready) return;
    AsyncStorage.setItem('lockin', JSON.stringify(data));
    plan(data.tasks);
    const sub = AppState.addEventListener('change', st => st === 'active' && plan(data.tasks));
    return () => sub.remove();
  }, [data, ready]);

  const open = t => setDraft(t || { title: '', note: '', due: Date.now() + 3600000, prio: 0, list, rep: 'Нет', nag: 5 });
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

  const end = new Date().setHours(23, 59, 59, 999);
  const shown = data.tasks
    .filter(t => tab === 'Сегодня' ? !t.done && t.due <= end : tab === 'Готово' ? t.done : !t.done && t.list === list)
    .sort((a, b) => a.due - b.due);
  const idea = IDEAS[new Date().getDate() % IDEAS.length];

  return (
    <SafeAreaView style={s.screen}>
      <ScrollView contentContainerStyle={s.body} keyboardShouldPersistTaps="handled">
        <Text style={s.h1}>{tab === 'Задачи' ? list : tab}</Text>
        <View style={s.quote}><Text style={s.qt}>{idea[0]}</Text><Text style={s.qs}>Идея: {idea[1]}</Text></View>
        {tab === 'Задачи' && <View style={s.wrap}>{LISTS.map(l => <Chip key={l} text={l} on={l === list} onPress={() => setList(l)} />)}</View>}
        {tab !== 'Привычки' && shown.map(t => (
          <View key={t.id} style={s.card}>
            <Pressable onPress={() => complete(t.id)} hitSlop={10}><Text style={[s.circle, { color: PRIO[t.prio][1] }]}>{t.done ? '●' : '○'}</Text></Pressable>
            <Pressable style={{ flex: 1 }} onPress={() => open(t)}>
              <Text style={s.title}>{t.title}</Text>
              <Text style={{ color: !t.done && t.due < Date.now() ? '#b3261e' : '#5b616e' }}>
                {new Date(t.due).toLocaleString('ru-RU', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })}
              </Text>
            </Pressable>
          </View>
        ))}
        {tab === 'Привычки' && <>
          <TextInput style={s.input} placeholder="Новая привычка" value={habit} onChangeText={setHabit} onSubmitEditing={addHabit} />
          {data.habits.map(h => (
            <Pressable key={h.id} style={s.card} onPress={() => toggle(h.id)} onLongPress={() => remove('habits', h.id)}>
              <Text style={[s.circle, { color: BLUE }]}>{h.days.includes(day()) ? '●' : '○'}</Text>
              <View><Text style={s.title}>{h.title}</Text><Text style={{ color: '#5b616e' }}>Серия, дней: {streak(h.days)}</Text></View>
            </Pressable>
          ))}
        </>}
      </ScrollView>
      {(tab === 'Задачи' || tab === 'Сегодня') && <Pressable style={s.plus} onPress={() => open()}><Text style={s.plusText}>+</Text></Pressable>}
      <View style={s.tabs}>{['Задачи', 'Сегодня', 'Привычки', 'Готово'].map(x => <Chip key={x} text={x} on={x === tab} onPress={() => setTab(x)} />)}</View>

      <Modal visible={!!draft} animationType="slide" presentationStyle="pageSheet" onRequestClose={() => setDraft(null)}>
        {draft && <ScrollView style={s.screen} contentContainerStyle={s.body} keyboardShouldPersistTaps="handled">
          <TextInput style={s.input} autoFocus placeholder="Что хотите сделать?" value={draft.title} onChangeText={title => setDraft({ ...draft, title })} />
          <TextInput style={s.input} placeholder="Описание" value={draft.note} onChangeText={note => setDraft({ ...draft, note })} />
          <DateTimePicker value={new Date(draft.due)} mode="datetime" display="spinner" locale="ru-RU" themeVariant="light"
            onChange={(e, d) => d && setDraft({ ...draft, due: d.getTime() })} />
          <Text>Приоритет</Text>
          <View style={s.wrap}>{PRIO.map(([p, c], i) => <Chip key={p} text={p} color={c} on={draft.prio === i} onPress={() => setDraft({ ...draft, prio: i })} />)}</View>
          <Text>Список</Text>
          <View style={s.wrap}>{LISTS.map(l => <Chip key={l} text={l} on={draft.list === l} onPress={() => setDraft({ ...draft, list: l })} />)}</View>
          <Text>Повтор</Text>
          <View style={s.wrap}>{REP.map(r => <Chip key={r} text={r} on={draft.rep === r} onPress={() => setDraft({ ...draft, rep: r })} />)}</View>
          <Text>Напоминать, пока не выполнено</Text>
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

const s = StyleSheet.create({
  screen: { flex: 1, backgroundColor: '#eef3ff' },
  body: { padding: 20, gap: 12, paddingBottom: 100 },
  h1: { fontSize: 32, fontWeight: '800' },
  quote: { backgroundColor: BLUE, borderRadius: 18, padding: 16 },
  qt: { color: '#fff', fontSize: 17 }, qs: { color: '#fff', marginTop: 8, fontSize: 13 },
  wrap: { flexDirection: 'row', flexWrap: 'wrap', gap: 8 },
  chip: { backgroundColor: '#fff', borderRadius: 12, paddingVertical: 12, paddingHorizontal: 14 },
  card: { backgroundColor: '#fff', borderRadius: 14, padding: 14, flexDirection: 'row', gap: 12, alignItems: 'center' },
  circle: { fontSize: 28 }, title: { fontSize: 17 },
  input: { backgroundColor: '#fff', borderRadius: 12, padding: 14, fontSize: 17 },
  plus: { position: 'absolute', right: 20, bottom: 110, width: 64, height: 64, borderRadius: 32, backgroundColor: BLUE, alignItems: 'center', justifyContent: 'center' },
  plusText: { color: '#fff', fontSize: 32 },
  tabs: { flexDirection: 'row', justifyContent: 'space-around', padding: 8 },
});
