# 角色模型来源

## 可以跟着应用一起分发

| 角色 | 文件 | 底模 | 作者 | 许可 |
|---|---|---|---|---|
| 林小满 | `genki.vrm` | VRoid 官方样例 [AvatarSample_A](https://vroid.pixiv.help/hc/en-us/articles/4402394424089) | pixiv VRoid Project | 可以改、可以免费再分发、可以商用，不用署名；不能把模型文件收费卖，不能标成 CC0 |
| 夏柠 | `tsundere.vrm` | VRoid 官方样例 AvatarSample_O（同一页条款） | pixiv VRoid Project | 同上 |
| 沈知意 | `oneesan.vrm` | 自制：VRoid Studio「新建」捏起，只用软件自带预设 | 本项目 | [官方说明](https://vroid.pixiv.help/hc/en-us/articles/4405813333657)：用 VRoid Studio 做的模型可以自由使用、商用；不能拿去做捏人工具 |
| 温念 | `iyashi.vrm` | 同上 | 本项目 | 同上 |

2026-12-30 换上。原件和可编辑工程都在 `D:\AIClaude\备份与素材\模型原件\`，图案是自己画的：

- 林小满：在 VRoid Studio 里换成自带的空白款卫衣、百褶裙、运动鞋、短袜，加一副自带的眼镜，用 `tool/prepare_xiaoman.py` 上色、把眼镜改成太阳镜推到头顶（`xiaoman_glasses.vrm`、`xiaoman_glasses.vroid`）。
- 夏柠：样例 O 是孩子的身材，先调成 161 厘米的成年体型和脸型，再换成空白款针织衫、百褶裙、乐福鞋、连裤袜，脸重新捏过（黑发、冷灰青眼），用 `tool/prepare_xianing.py` 上色、加发带（`xianing.vrm`、`xianing.vroid`）。
- 沈知意：按人设重新设计，深棕长发、奶白短西装、黑高领、包臀裙、黑丝高跟，用 `tool/prepare_zhiyi.py` 上色（`zhiyi.vrm`、`zhiyi.vroid`）。
- 温念：重新设计，奶茶色齐肩发、猫耳、粉色针织开衫，用 `tool/prepare_wennian.py` 上色（`wennian.vrm`、`wennian.vroid`）。

## 可以再分发，但必须署名

三个原模型都是 VRoid Hub 上 [Mijuuri](https://hub.vroid.com/en/users/51182197) 的作品，许可是：可以改、可以再分发、可以商用，**必须署名**，不能用于色情表现。

| 角色 | 文件 | 原模型 | 我们改了什么 |
|---|---|---|---|
| 苏晚 | `senpai.vrm` | [Girl](https://hub.vroid.com/en/characters/4868013692147345810/models/5941853961495190026) | 脸、头发、骨架是原模型的，肤色调白；身体、长大衣、针织内搭、西裤、高跟短靴在 VRoid Studio 里用自带模板新做（`suwan_coat.vroid`），用 `tool/prepare_suwan.py` 接上、上色 |
| 拉姆 | `ram.vrm` | [Ram / Rem - Ram](https://hub.vroid.com/en/characters/5146862310943805824/models/791936612988176346) | 衣服加了面料质感（`tool/prepare_guests.py`） |
| 蕾姆 | `rem.vrm` | [Ram / Rem - Rem](https://hub.vroid.com/en/characters/5146862310943805824/models/2201949042460266574) | 同上 |

蕾姆的作者写在模型文件里；苏晚、拉姆的文件里没写，2026-12-31 按缩略图和许可条款在作者页面上对出来的。

拉姆、蕾姆是《Re:从零开始的异世界生活》的角色。模型作者允许分发，不等于原作版权方也允许。

坐着时的裙子形状、头发垂度、肤色都是应用加载后在内存里调的。

## 以前用过、不能再分发的

旧林小满（takamitsu_h）、旧夏柠（リュミエ）、旧沈知意（Sixz 的 Rine）、旧温念（wawari w 的 わたあめ）只留在作者本机，不在公开仓库里。
