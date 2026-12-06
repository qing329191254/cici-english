using UnityEngine;
using UnityEngine.UI;
using UnityEngine.EventSystems;

namespace Cici.Matchy
{
    public enum CardLang
    {
        En,
        Zh
    }

    /// <summary>
    /// 单张明牌。样式优先用 Sprite 皮肤（可从 Asset Store 换皮），没有皮肤时走程序生成底。
    /// </summary>
    public class MatchCardView : MonoBehaviour, IPointerClickHandler
    {
        public string PairId { get; private set; }
        public CardLang Lang { get; private set; }
        public bool Matched { get; private set; }
        public bool Selected { get; private set; }

        [SerializeField] Image background;
        [SerializeField] Image frame;
        [SerializeField] Image selectedFrame;
        [SerializeField] Text label;
        [SerializeField] CanvasGroup canvasGroup;

        System.Action<MatchCardView> _onClick;
        Color _normalFrameColor;

        public void Setup(
            string pairId,
            CardLang lang,
            string text,
            Color frameColor,
            Sprite bgSprite,
            Sprite frameSprite,
            Sprite selectedSprite,
            Font font,
            System.Action<MatchCardView> onClick)
        {
            PairId = pairId;
            Lang = lang;
            Matched = false;
            Selected = false;
            _onClick = onClick;
            _normalFrameColor = frameColor;

            if (label != null)
            {
                label.text = text;
                label.font = font;
                label.fontSize = lang == CardLang.En ? 36 : 38;
                label.color = new Color(0.42f, 0.27f, 0.14f);
                label.alignment = TextAnchor.MiddleCenter;
                label.horizontalOverflow = HorizontalWrapMode.Wrap;
                label.verticalOverflow = VerticalWrapMode.Truncate;
            }

            if (background != null)
            {
                background.sprite = bgSprite;
                background.type = bgSprite != null ? Image.Type.Sliced : Image.Type.Simple;
                background.color = bgSprite != null
                    ? Color.white
                    : new Color(1f, 0.97f, 0.9f);
            }

            if (frame != null)
            {
                frame.sprite = frameSprite;
                frame.type = frameSprite != null ? Image.Type.Sliced : Image.Type.Simple;
                frame.color = frameSprite != null ? Color.white : frameColor;
                frame.enabled = true;
            }

            if (selectedFrame != null)
            {
                selectedFrame.sprite = selectedSprite;
                selectedFrame.type = selectedSprite != null ? Image.Type.Sliced : Image.Type.Simple;
                selectedFrame.color = Color.white;
                selectedFrame.enabled = false;
            }

            if (canvasGroup != null)
            {
                canvasGroup.alpha = 1f;
                canvasGroup.blocksRaycasts = true;
            }

            transform.localScale = Vector3.one;
        }

        public void SetSelected(bool selected)
        {
            Selected = selected;
            if (selectedFrame != null)
            {
                selectedFrame.enabled = selected;
            }

            if (frame != null)
            {
                // 选中时隐藏普通框，避免和金色选中框叠色
                frame.enabled = !selected;
            }

            transform.localScale = selected ? Vector3.one * 1.05f : Vector3.one;
        }

        public void PlayMatchAndHide(float duration, System.Action onDone)
        {
            Matched = true;
            if (canvasGroup != null)
            {
                canvasGroup.blocksRaycasts = false;
            }

            StartCoroutine(MatchAnim(duration, onDone));
        }

        System.Collections.IEnumerator MatchAnim(float duration, System.Action onDone)
        {
            var t = 0f;
            var start = transform.localScale;
            while (t < duration)
            {
                t += Time.unscaledDeltaTime;
                var p = Mathf.Clamp01(t / duration);
                transform.localScale = Vector3.Lerp(start, Vector3.one * 0.15f, p);
                if (canvasGroup != null)
                {
                    canvasGroup.alpha = 1f - p;
                }

                yield return null;
            }

            if (canvasGroup != null)
            {
                canvasGroup.alpha = 0f;
            }

            onDone?.Invoke();
        }

        public void OnPointerClick(PointerEventData eventData)
        {
            if (Matched) return;
            _onClick?.Invoke(this);
        }

        public static MatchCardView Create(
            Transform parent,
            string name,
            Font font)
        {
            var root = new GameObject(name, typeof(RectTransform), typeof(CanvasGroup), typeof(MatchCardView));
            root.transform.SetParent(parent, false);
            var view = root.GetComponent<MatchCardView>();
            view.canvasGroup = root.GetComponent<CanvasGroup>();

            var rt = root.GetComponent<RectTransform>();
            rt.anchorMin = Vector2.zero;
            rt.anchorMax = Vector2.one;
            rt.offsetMin = Vector2.zero;
            rt.offsetMax = Vector2.zero;

            view.background = CreateImage(root.transform, "Bg", new Color(1f, 0.97f, 0.9f));
            view.frame = CreateImage(root.transform, "Frame", new Color(1f, 0.6f, 0.3f));
            view.selectedFrame = CreateImage(root.transform, "Selected", new Color(1f, 0.8f, 0.2f));
            view.selectedFrame.enabled = false;

            var labelGo = new GameObject("Label", typeof(RectTransform), typeof(Text));
            labelGo.transform.SetParent(root.transform, false);
            var lrt = labelGo.GetComponent<RectTransform>();
            lrt.anchorMin = Vector2.zero;
            lrt.anchorMax = Vector2.one;
            lrt.offsetMin = new Vector2(18, 18);
            lrt.offsetMax = new Vector2(-18, -18);
            view.label = labelGo.GetComponent<Text>();
            view.label.font = font;
            view.label.raycastTarget = false;

            // 让点击落到根节点
            view.background.raycastTarget = true;
            view.frame.raycastTarget = false;
            view.selectedFrame.raycastTarget = false;

            return view;
        }

        static Image CreateImage(Transform parent, string name, Color color)
        {
            var go = new GameObject(name, typeof(RectTransform), typeof(CanvasRenderer), typeof(Image));
            go.transform.SetParent(parent, false);
            var rt = go.GetComponent<RectTransform>();
            rt.anchorMin = Vector2.zero;
            rt.anchorMax = Vector2.one;
            rt.offsetMin = Vector2.zero;
            rt.offsetMax = Vector2.zero;
            var img = go.GetComponent<Image>();
            img.color = color;
            img.raycastTarget = false;
            return img;
        }
    }
}
