using UnityEngine;

namespace Cici.Matchy
{
    public class MatchyAudio : MonoBehaviour
    {
        public static MatchyAudio Instance { get; private set; }

        [SerializeField] AudioSource bgmSource;
        [SerializeField] AudioSource sfxSource;

        bool _bgmOn = true;

        void Awake()
        {
            Instance = this;
            if (bgmSource == null)
            {
                bgmSource = gameObject.AddComponent<AudioSource>();
                bgmSource.loop = true;
                bgmSource.playOnAwake = false;
                bgmSource.volume = 0.35f;
            }

            if (sfxSource == null)
            {
                sfxSource = gameObject.AddComponent<AudioSource>();
                sfxSource.loop = false;
                sfxSource.playOnAwake = false;
                sfxSource.volume = 0.7f;
            }
        }

        public void ConfigureClips(AudioClip bgm, AudioClip tap, AudioClip match, AudioClip win)
        {
            bgmSource.clip = bgm;
            _tap = tap;
            _match = match;
            _win = win;
            if (_bgmOn && bgm != null)
            {
                bgmSource.Play();
            }
        }

        AudioClip _tap;
        AudioClip _match;
        AudioClip _win;

        public bool BgmOn => _bgmOn;

        public void ToggleBgm()
        {
            _bgmOn = !_bgmOn;
            if (_bgmOn)
            {
                if (!bgmSource.isPlaying) bgmSource.Play();
            }
            else
            {
                bgmSource.Pause();
            }
        }

        public void PlayTap() => PlaySfx(_tap);
        public void PlayMatch() => PlaySfx(_match);
        public void PlayWin() => PlaySfx(_win);

        void PlaySfx(AudioClip clip)
        {
            if (clip == null || sfxSource == null) return;
            sfxSource.PlayOneShot(clip);
        }

        void OnApplicationPause(bool pauseStatus)
        {
            if (pauseStatus) bgmSource.Pause();
            else if (_bgmOn && bgmSource.clip != null) bgmSource.UnPause();
        }
    }
}
