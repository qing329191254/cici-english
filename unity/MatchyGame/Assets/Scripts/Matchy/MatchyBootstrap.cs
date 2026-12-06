using UnityEngine;

namespace Cici.Matchy
{
    /// <summary>
    /// 空场景启动器：运行后自动挂上 MatchyGameController。
    /// 在 Unity 里打开任意空场景，把本脚本挂到空物体上即可 Play。
    /// </summary>
    public class MatchyBootstrap : MonoBehaviour
    {
        [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.AfterSceneLoad)]
        static void AutoStart()
        {
            if (FindObjectOfType<MatchyGameController>() != null) return;
            var go = new GameObject("MatchyGame");
            go.AddComponent<MatchyAudio>();
            go.AddComponent<MatchyGameController>();
        }
    }
}
