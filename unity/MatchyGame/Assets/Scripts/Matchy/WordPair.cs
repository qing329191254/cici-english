namespace Cici.Matchy
{
    [System.Serializable]
    public class WordPair
    {
        public string Id;
        public string English;
        public string Chinese;

        public WordPair(string id, string english, string chinese)
        {
            Id = id;
            English = english;
            Chinese = chinese;
        }
    }
}
