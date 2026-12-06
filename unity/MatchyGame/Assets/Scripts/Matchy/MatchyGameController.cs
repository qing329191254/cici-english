using System.Collections.Generic;
using UnityEngine;
using UnityEngine.UI;

namespace Cici.Matchy
{
    /// <summary>
    /// Matchy 对对碰：全部明牌，中英配对消除。
    /// 运行时搭建 UI，方便无场景资源时也能跑通；后续可换成 Asset Store 皮肤。
    /// </summary>
    public class MatchyGameController : MonoBehaviour
    {
        const int PairCount = 6;
        const int Cols = 3;

        static readonly WordPair[] DemoWords =
        {
            new WordPair("apple", "apple", "苹果"),
            new WordPair("book", "book", "书"),
            new WordPair("cat", "cat", "猫"),
            new WordPair("dog", "dog", "狗"),
            new WordPair("school", "school", "学校"),
            new WordPair("water", "water", "水"),
            new WordPair("happy", "happy", "开心的"),
            new WordPair("friend", "friend", "朋友"),
            new WordPair("music", "music", "音乐"),
            new WordPair("orange", "orange", "橙子"),
            new WordPair("run", "run", "跑步"),
            new WordPair("jump", "jump", "跳"),
        };

        static readonly Color[] FrameColors =
        {
            new Color(1.00f, 0.59f, 0.28f), // orange
            new Color(1.00f, 0.42f, 0.62f), // pink
            new Color(0.38f, 0.69f, 0.94f), // blue
            new Color(0.67f, 0.52f, 0.95f), // purple
            new Color(0.18f, 0.78f, 0.76f), // teal
            new Color(0.24f, 0.86f, 0.59f), // green
        };

        [Header("Optional skin sprites (9-slice preferred)")]
        public Sprite cardBgSprite;
        public Sprite[] frameSprites;
        public Sprite selectedSprite;

        [Header("Optional audio")]
        public AudioClip bgmClip;
        public AudioClip tapClip;
        public AudioClip matchClip;
        public AudioClip winClip;

        readonly List<MatchCardView> _cards = new List<MatchCardView>();
        MatchCardView _selected;
        bool _locked;
        bool _finished;
        int _moves;
        float _seconds;
        Text _timerText;
        Text _musicText;
        Text _hintText;
        Transform _grid;
        Font _font;
        GameObject _winPanel;

        void Start()
        {
            _font = Resources.GetBuiltinResource<Font>("LegacyRuntime.ttf");
            if (_font == null)
            {
                _font = Resources.GetBuiltinResource<Font>("Arial.ttf");
            }

            EnsureEventSystem();
            BuildUi();
            var audio = gameObject.GetComponent<MatchyAudio>();
            if (audio == null) audio = gameObject.AddComponent<MatchyAudio>();
            audio.ConfigureClips(bgmClip, tapClip, matchClip, winClip);

            StartNewRound();
        }

        void Update()
        {
            if (_finished) return;
            _seconds += Time.unscaledDeltaTime;
            if (_timerText != null)
            {
                _timerText.text = $"{Mathf.FloorToInt(_seconds)}s";
            }
        }

        void EnsureEventSystem()
        {
            if (FindObjectOfType<UnityEngine.EventSystems.EventSystem>() != null) return;
            var es = new GameObject("EventSystem",
                typeof(UnityEngine.EventSystems.EventSystem),
                typeof(UnityEngine.EventSystems.StandaloneInputModule));
            DontDestroyOnLoad(es);
        }

        void BuildUi()
        {
            var canvasGo = new GameObject("Canvas", typeof(Canvas), typeof(CanvasScaler), typeof(GraphicRaycaster));
            var canvas = canvasGo.GetComponent<Canvas>();
            canvas.renderMode = RenderMode.ScreenSpaceOverlay;
            var scaler = canvasGo.GetComponent<CanvasScaler>();
            scaler.uiScaleMode = CanvasScaler.ScaleMode.ScaleWithScreenSize;
            scaler.referenceResolution = new Vector2(1080, 1920);
            scaler.matchWidthOrHeight = 0.5f;

            // Background
            var bg = CreateUiImage(canvasGo.transform, "Bg");
            bg.color = new Color(1f, 0.72f, 0.35f);

            // Top bar
            var top = CreateUiPanel(canvasGo.transform, "Top",
                new Vector2(0, 1), new Vector2(1, 1), new Vector2(0, -140), new Vector2(0, 0));
            CreateUiText(top, "Title", "Matchy", 52, TextAnchor.MiddleLeft,
                new Vector2(0, 0), new Vector2(0.5f, 1), new Vector2(40, 20), new Vector2(-20, -20));

            _timerText = CreateUiText(top, "Timer", "0s", 34, TextAnchor.MiddleRight,
                new Vector2(0.55f, 0), new Vector2(0.78f, 1), new Vector2(0, 30), new Vector2(-10, -30));

            var musicBtn = CreateUiButton(top, "Music", "音乐", () =>
            {
                MatchyAudio.Instance?.ToggleBgm();
                var on = MatchyAudio.Instance == null || MatchyAudio.Instance.BgmOn;
                _musicText.text = on ? "音乐" : "静音";
            }, new Vector2(0.8f, 0), new Vector2(1, 1), new Vector2(10, 30), new Vector2(-30, -30));
            _musicText = musicBtn.GetComponentInChildren<Text>();

            var backBtn = CreateUiButton(top, "Back", "返回", () =>
            {
#if UNITY_ANDROID && !UNITY_EDITOR
                // 给 Flutter 宿主：关闭当前 Unity Activity
                using (var unityPlayer = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                {
                    var activity = unityPlayer.GetStatic<AndroidJavaObject>("currentActivity");
                    activity.Call("finish");
                }
#else
                Debug.Log("Matchy back pressed");
                Application.Quit();
#endif
            }, new Vector2(0, 0), new Vector2(0, 1), new Vector2(20, 30), new Vector2(140, -30));

            _hintText = CreateUiText(canvasGo.transform, "Hint",
                "选出意思相同的中英文，配对成功就会消除",
                28, TextAnchor.MiddleCenter,
                new Vector2(0, 1), new Vector2(1, 1),
                new Vector2(40, -180), new Vector2(-40, -240));
            _hintText.color = new Color(0.6f, 0.42f, 0.27f);

            // Grid area
            var gridHost = CreateUiPanel(canvasGo.transform, "GridHost",
                new Vector2(0, 0), new Vector2(1, 1),
                new Vector2(24, 24), new Vector2(-24, -260));
            var grid = new GameObject("Grid", typeof(RectTransform), typeof(GridLayoutGroup));
            grid.transform.SetParent(gridHost, false);
            var grt = grid.GetComponent<RectTransform>();
            grt.anchorMin = Vector2.zero;
            grt.anchorMax = Vector2.one;
            grt.offsetMin = Vector2.zero;
            grt.offsetMax = Vector2.zero;
            var layout = grid.GetComponent<GridLayoutGroup>();
            layout.constraint = GridLayoutGroup.Constraint.FixedColumnCount;
            layout.constraintCount = Cols;
            layout.spacing = new Vector2(16, 16);
            layout.padding = new RectOffset(8, 8, 8, 8);
            layout.childAlignment = TextAnchor.MiddleCenter;
            layout.cellSize = new Vector2(300, 360);
            _grid = grid.transform;

            // Win panel
            _winPanel = CreateUiPanel(canvasGo.transform, "Win",
                Vector2.zero, Vector2.one, Vector2.zero, Vector2.zero).gameObject;
            var dim = _winPanel.GetComponent<Image>();
            dim.color = new Color(0, 0, 0, 0.45f);
            var box = CreateUiPanel(_winPanel.transform, "Box",
                new Vector2(0.5f, 0.5f), new Vector2(0.5f, 0.5f),
                new Vector2(-280, -180), new Vector2(280, 180));
            box.GetComponent<Image>().color = Color.white;
            CreateUiText(box.transform, "WinTitle", "配对完成！", 44, TextAnchor.MiddleCenter,
                new Vector2(0, 0.55f), new Vector2(1, 1), new Vector2(20, -20), new Vector2(-20, -20));
            CreateUiButton(box.transform, "Again", "再来一局", () =>
            {
                _winPanel.SetActive(false);
                StartNewRound();
            }, new Vector2(0.1f, 0.08f), new Vector2(0.48f, 0.35f), Vector2.zero, Vector2.zero);
            CreateUiButton(box.transform, "Leave", "返回", () =>
            {
#if UNITY_ANDROID && !UNITY_EDITOR
                using (var unityPlayer = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                {
                    var activity = unityPlayer.GetStatic<AndroidJavaObject>("currentActivity");
                    activity.Call("finish");
                }
#else
                Application.Quit();
#endif
            }, new Vector2(0.52f, 0.08f), new Vector2(0.9f, 0.35f), Vector2.zero, Vector2.zero);
            _winPanel.SetActive(false);
        }

        void StartNewRound()
        {
            foreach (Transform child in _grid) Destroy(child.gameObject);
            _cards.Clear();
            _selected = null;
            _locked = false;
            _finished = false;
            _moves = 0;
            _seconds = 0;

            var pool = new List<WordPair>(DemoWords);
            Shuffle(pool);
            var picked = pool.GetRange(0, Mathf.Min(PairCount, pool.Count));

            var items = new List<(WordPair pair, CardLang lang, string text)>();
            foreach (var p in picked)
            {
                items.Add((p, CardLang.En, p.English));
                items.Add((p, CardLang.Zh, p.Chinese));
            }

            Shuffle(items);

            for (var i = 0; i < items.Count; i++)
            {
                var item = items[i];
                var cell = new GameObject($"Cell_{i}", typeof(RectTransform));
                cell.transform.SetParent(_grid, false);
                var card = MatchCardView.Create(cell.transform, $"Card_{i}", _font);
                var color = FrameColors[i % FrameColors.Length];
                Sprite frameSp = null;
                if (frameSprites != null && frameSprites.Length > 0)
                {
                    frameSp = frameSprites[i % frameSprites.Length];
                }

                card.Setup(
                    item.pair.Id,
                    item.lang,
                    item.text,
                    color,
                    cardBgSprite,
                    frameSp,
                    selectedSprite,
                    _font,
                    OnCardClicked);
                _cards.Add(card);
            }
        }

        void OnCardClicked(MatchCardView card)
        {
            if (_locked || _finished || card.Matched) return;

            if (_selected == card)
            {
                card.SetSelected(false);
                _selected = null;
                return;
            }

            if (_selected == null)
            {
                MatchyAudio.Instance?.PlayTap();
                card.SetSelected(true);
                _selected = card;
                return;
            }

            if (_selected.Lang == card.Lang)
            {
                MatchyAudio.Instance?.PlayTap();
                _selected.SetSelected(false);
                card.SetSelected(true);
                _selected = card;
                return;
            }

            _moves++;
            var first = _selected;
            first.SetSelected(false);
            _selected = null;

            if (first.PairId == card.PairId)
            {
                _locked = true;
                MatchyAudio.Instance?.PlayMatch();
                var pending = 2;
                void Done()
                {
                    pending--;
                    if (pending > 0) return;
                    _locked = false;
                    if (_cards.TrueForAll(c => c.Matched))
                    {
                        _finished = true;
                        MatchyAudio.Instance?.PlayWin();
                        _winPanel.SetActive(true);
                        var title = _winPanel.transform.Find("Box/WinTitle")?.GetComponent<Text>();
                        if (title != null)
                        {
                            title.text = $"配对完成！\n用时 {Mathf.FloorToInt(_seconds)} 秒 · 操作 {_moves} 次";
                        }
                    }
                }

                first.PlayMatchAndHide(0.35f, Done);
                card.PlayMatchAndHide(0.35f, Done);
                return;
            }

            _locked = true;
            StartCoroutine(MismatchDelay());
        }

        System.Collections.IEnumerator MismatchDelay()
        {
            yield return new WaitForSecondsRealtime(0.2f);
            _locked = false;
        }

        static void Shuffle<T>(IList<T> list)
        {
            for (var i = list.Count - 1; i > 0; i--)
            {
                var j = Random.Range(0, i + 1);
                (list[i], list[j]) = (list[j], list[i]);
            }
        }

        static Image CreateUiImage(Transform parent, string name)
        {
            var go = new GameObject(name, typeof(RectTransform), typeof(CanvasRenderer), typeof(Image));
            go.transform.SetParent(parent, false);
            var rt = go.GetComponent<RectTransform>();
            rt.anchorMin = Vector2.zero;
            rt.anchorMax = Vector2.one;
            rt.offsetMin = Vector2.zero;
            rt.offsetMax = Vector2.zero;
            return go.GetComponent<Image>();
        }

        static RectTransform CreateUiPanel(
            Transform parent,
            string name,
            Vector2 anchorMin,
            Vector2 anchorMax,
            Vector2 offsetMin,
            Vector2 offsetMax)
        {
            var go = new GameObject(name, typeof(RectTransform), typeof(CanvasRenderer), typeof(Image));
            go.transform.SetParent(parent, false);
            var rt = go.GetComponent<RectTransform>();
            rt.anchorMin = anchorMin;
            rt.anchorMax = anchorMax;
            rt.offsetMin = offsetMin;
            rt.offsetMax = offsetMax;
            go.GetComponent<Image>().color = new Color(1, 1, 1, 0.001f);
            return rt;
        }

        static Text CreateUiText(
            Transform parent,
            string name,
            string content,
            int size,
            TextAnchor align,
            Vector2 anchorMin,
            Vector2 anchorMax,
            Vector2 offsetMin,
            Vector2 offsetMax)
        {
            var go = new GameObject(name, typeof(RectTransform), typeof(Text));
            go.transform.SetParent(parent, false);
            var rt = go.GetComponent<RectTransform>();
            rt.anchorMin = anchorMin;
            rt.anchorMax = anchorMax;
            rt.offsetMin = offsetMin;
            rt.offsetMax = offsetMax;
            var text = go.GetComponent<Text>();
            text.text = content;
            text.fontSize = size;
            text.alignment = align;
            text.color = new Color(0.48f, 0.29f, 0.09f);
            text.font = Resources.GetBuiltinResource<Font>("LegacyRuntime.ttf")
                        ?? Resources.GetBuiltinResource<Font>("Arial.ttf");
            text.raycastTarget = false;
            return text;
        }

        static Button CreateUiButton(
            Transform parent,
            string name,
            string label,
            UnityEngine.Events.UnityAction onClick,
            Vector2 anchorMin,
            Vector2 anchorMax,
            Vector2 offsetMin,
            Vector2 offsetMax)
        {
            var go = new GameObject(name, typeof(RectTransform), typeof(CanvasRenderer), typeof(Image), typeof(Button));
            go.transform.SetParent(parent, false);
            var rt = go.GetComponent<RectTransform>();
            rt.anchorMin = anchorMin;
            rt.anchorMax = anchorMax;
            rt.offsetMin = offsetMin;
            rt.offsetMax = offsetMax;
            var img = go.GetComponent<Image>();
            img.color = new Color(1f, 1f, 1f, 0.92f);
            var btn = go.GetComponent<Button>();
            btn.onClick.AddListener(onClick);
            CreateUiText(go.transform, "Label", label, 30, TextAnchor.MiddleCenter,
                Vector2.zero, Vector2.one, new Vector2(8, 8), new Vector2(-8, -8));
            return btn;
        }
    }
}
