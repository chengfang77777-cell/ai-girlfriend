# 环境声来源（2026-12-31）

白噪音（`assets/web/audio/`）和天气声（`assets/ambience/`）都是实地录音。雨、壁炉、咖啡馆三条是 Freesound 上 CC0 的单条立体声实录，只剪头尾、调响度，不混音、不压平起伏；其余从两个开源白噪音应用的素材里挑的，再剪辑、滤波、调响度。

天气声另外处理成在屋里听到的样子：过一遍窗户（高频衰减得多）、加小房间的回响（约 0.4 秒），雨天混进雨点打在玻璃上的声音，整体比白噪音轻 5 dB 左右。

| 文件 | 用到的录音 | 许可 |
|---|---|---|
| `rain.mp3` | [Stereo Interior Rain on Window](https://freesound.org/s/845591/)（AderuMoro） | CC0 |
| `fireplace.mp3` | [Aachen_Burning Fireplace Crackling Fire Sounds](https://freesound.org/s/501417/)（visionear） | CC0 |
| `cafe.mp3` | [Ambience Coffee Shop 2](https://freesound.org/s/233281/)（JarredGibb） | CC0 |
| `drizzle.mp3`、`heavy_rain.mp3` | [Rain](https://freesound.org/people/alex36917/sounds/524605/)（alex36917，来自 Blanket）；light-rain、heavy-rain、rain-on-window（Moodist） | CC BY 4.0；Pixabay / CC0 |
| `ocean.mp3` | [Waves](https://freesound.org/people/Luftrum/sounds/48412/)（Luftrum，来自 Blanket） | CC BY 4.0 |
| `forest.mp3` | [Birds](https://freesound.org/people/kvgarlic/sounds/156826/)（kvgarlic，来自 Blanket）；wind-in-trees（Moodist） | CC0；Pixabay / CC0 |
| `crickets.mp3` | [Crickets Chirping At Night](https://soundbible.com/2083-Crickets-Chirping-At-Night.html)（Lisa Redfern，来自 Blanket） | 公有领域 |
| `breeze.mp3`、`thunder_1～3.mp3`、`bird_1～4.mp3` | wind、thunder、birds（Moodist） | Pixabay / CC0 |

- [Blanket](https://github.com/rafaelmardojai/blanket) 逐条写了作者和许可（SOUNDS_LICENSING.md）。
- [Moodist](https://github.com/remvze/moodist) 只说素材是 Pixabay 或 CC0 许可，没写每一条的出处。两种都可以免费放在应用里用，但 Pixabay 的不能单独拿出来再分发。
