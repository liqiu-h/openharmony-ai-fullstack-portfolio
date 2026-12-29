# 鏍″洯AI鍔╂墜锛圕ampusAI锛?
> 瀹為獙 5 閰嶅宸ョ▼锛氬畨鍏ㄥ彲鎺с€佸甫涓婁笅鏂囩殑鏍″洯闂瓟搴旂敤銆?> HarmonyOS / ArkTS / Stage 妯″瀷锛孌evEco Studio 26.0.0锛孲DK API 26銆?
## 涓€銆佽繖涓伐绋嬪仛浜嗕粈涔?
- 鑱婂ぉ涓婚〉锛氭秷鎭皵娉°€佹杩庨〉蹇嵎闂銆佹祦寮忛€愬瓧杈撳嚭銆侀棯鐑佸厜鏍囥€佽嚜鍔ㄦ粴鍔紱
- 澶фā鍨嬭姹傦細`requestInStream` 娴佸紡璇锋眰锛孲SE 瑙ｆ瀽锛堟嫾琛?/ 娴佸紡瑙ｇ爜 / 鍧忕墖娈靛閿欙級锛?- 澶氳疆涓婁笅鏂囷細system 鎻愮ず鍥涜绱?+ 鏈€杩?6 杞?/ 4000 瀛楅绠楄鍓紱
- 鐢熸垚鎺у埗锛氬仠姝㈢敓鎴愩€侀噸鏂扮敓鎴愩€佹柊寤轰細璇濄€佹竻绌轰細璇濓紱
- 寮傚父鍙嶉锛欻TTP 鐘舵€佺爜涓庣綉缁滈敊璇爜缈昏瘧鎴愩€屽師鍥?+ 涓嬩竴姝?+ 閲嶈瘯銆嶏紱
- 鎸佷箙鍖栵細Preferences 淇濆瓨鏈€澶?20 涓細璇濅笌璁剧疆锛屽巻鍙查〉鍙洖鐪嬨€佸崟鏉″垹闄ゃ€佸叏閮ㄦ竻闄わ紱
- 鏈湴鏍″洯鐭ヨ瘑搴擄細`rawfile/campus_knowledge.json` 鎸夊叧閿瘝鍛戒腑锛屼綔涓?system 璧勬枡娉ㄥ叆锛屾潵婧愭樉绀?馃摎锛?- 鑱旂綉鎼滅储锛氳姹傚甫 `search:true`锛岀數鑴戜唬鐞嗗厛鎼滅綉椤靛啀鎶婃憳瑕佸拰鏉ユ簮浜ょ粰妯″瀷锛屾潵婧愭樉绀?馃寪锛?- 瀹夊叏锛氫唬鐞嗘ā寮忎笅 App 鍐?*涓嶅惈浠讳綍瀵嗛挜**锛涚洿杩炴ā寮忕殑瀵嗛挜鍙湪璁剧疆椤佃繍琛屾椂杈撳叆锛屾悳绱?key 涔熷彧鏀剧數鑴戙€?
## 浜屻€佺洰褰曠粨鏋?
```
CampusAI/
鈹溾攢 AppScope/app.json5                    搴旂敤绾ч厤缃紙鍖呭悕銆佺増鏈€佸浘鏍囷級
鈹溾攢 entry/src/main/module.json5           妯″潡閰嶇疆 + 缃戠粶鏉冮檺
鈹溾攢 entry/src/main/ets/
鈹? 鈹溾攢 entryability/EntryAbility.ets      鍏ュ彛锛屽姞杞?pages/Index
鈹? 鈹溾攢 model/ChatModels.ets               ChatMessage / ApiMessage / SourceItem / 瀛樺偍杞崲
鈹? 鈹溾攢 common/AppSettings.ets             杩愯鏃堕厤缃紙鍦板潃銆佹ā寮忋€佹ā鍨嬨€佸瘑閽ャ€佽仈缃戝紑鍏筹級
鈹? 鈹溾攢 common/Prompts.ets                 绯荤粺鎻愮ず鍥涜绱?+ 蹇嵎闂
鈹? 鈹溾攢 common/KnowledgeBase.ets           鏈湴鏍″洯鐭ヨ瘑搴擄細鍔犺浇銆佸尮閰嶃€佹敞鍏?鈹? 鈹溾攢 service/LlmService.ets             娴佸紡璇锋眰銆乻eq 浣滃簾鏃у洖璋冦€佸仠姝?鈹? 鈹溾攢 service/SseParser.ets              缂撳啿鍖烘嫾琛屻€乀extDecoder 娴佸紡瑙ｇ爜銆佹潵婧愪簨浠?鈹? 鈹溾攢 service/ContextBuilder.ets         缁勮骞惰鍓笂涓嬫枃锛堝惈鐭ヨ瘑搴撹祫鏂欙級
鈹? 鈹溾攢 service/ErrorText.ets              鐘舵€佺爜/閿欒鐮?鈫?涓枃鎻愮ず
鈹? 鈹溾攢 storage/ChatStore.ets              Preferences 浼氳瘽涓庤缃寔涔呭寲
鈹? 鈹溾攢 components/MessageBubble.ets       姘旀场缁勪欢锛園ObjectLink锛? 鍙傝€冩潵婧?鈹? 鈹斺攢 pages/Index.ets                    鑱婂ぉ涓婚〉
鈹? 鈹溾攢 pages/HistoryPage.ets              浼氳瘽鍘嗗彶椤?鈹? 鈹斺攢 pages/SettingsPage.ets             璁剧疆椤碉紙鍚€滃洖绛斿墠鍏堣仈缃戞悳绱⑩€濆紑鍏筹級
鈹溾攢 entry/src/main/resources/rawfile/campus_knowledge.json   鏈湴鏍″洯鐭ヨ瘑搴?鈹斺攢 entry/src/main/resources/base/profile/main_pages.json   涓変釜椤甸潰娉ㄥ唽
```

## 涓夈€佸揩閫熷紑濮?
1. **鍚姩浠ｇ悊锛堟ā鎷熸ā寮忥級**锛屽湪鐢佃剳涓婃墽琛岋細

   ```powershell
   cd "<project-path>"
   $env:MOCK="1"
   py aiProxy.py
   ```

   > 鏈満 `python` 涓嶅湪 PATH锛岀敤 `py` 鍚姩鍣ㄥ嵆鍙紙Python 3.13锛宍D:\python`锛夈€?
   娴忚鍣ㄨ闂?<http://127.0.0.1:8787/health>锛屽簲杩斿洖 `{"ok": true, "mode": "mock"}`銆?
2. **鐢?DevEco Studio 鎵撳紑鏈伐绋?*锛堣矾寰勫繀椤绘槸绾嫳鏂囷紝瑙佷笅鏂硅鏄庯級銆?
3. **绛惧悕骞惰繍琛?*锛欶ile 鈫?Project Structure 鈫?Signing Configs 鈫?鍕鹃€?   *Automatically generate signature* 鈫?Run 'entry'銆?
4. **App 璁剧疆椤?*濉啓锛?   - 鎺ュ叆妯″紡锛氫唬鐞嗘ā寮?   - 浠ｇ悊鍦板潃锛歚http://鐢佃剳灞€鍩熺綉IP:8787/v1/chat/completions`
   - 妯″瀷鍚嶇О锛歚mock-model`

   鐒跺悗鍥炶亰澶╅〉鍙戙€屼綘濂姐€嶏紝鍗冲彲鐪嬪埌閫愬瓧杈撳嚭銆?
5. **鑱旂綉鎼滅储锛堝彲閫夛紝鑰佸笀鏂板瑕佹眰锛?*锛氶粯璁ょ敤 Bing锛堝厤 key锛夛紝璐ㄩ噺涓€鑸紱
   鎯虫洿鍑嗗氨鎹㈠崥鏌ユ垨 Tavily锛屾妸 key 鏀剧數鑴戠幆澧冨彉閲忓悗閲嶅惎浠ｇ悊锛?
   ```powershell
   $env:SEARCH_PROVIDER = "bocha"     # 鎴?tavily
   $env:SEARCH_KEY = "鎼滅储鏈嶅姟鐨刱ey"
   py aiProxy.py
   ```

   App 璁剧疆椤电殑銆屽洖绛斿墠鍏堣仈缃戞悳绱€嶆帶鍒舵槸鍚︽悳绱紱鎼滅储鐢辩數鑴戜唬鐞嗘墽琛岋紝
   App 閲屼笉鏀炬悳绱?key銆?
## 鍥涖€侀噸瑕佽鏄?
- **宸ョ▼蹇呴』鏀惧湪绾嫳鏂囪矾寰?*锛歨vigor 6.26 浼氭牎楠屽伐绋嬭矾寰勶紝涓枃璺緞鐩存帴鎶?  `00306003 INVALID_PROJECT_PATH`銆傛墍浠ユ湰宸ョ▼鏀惧湪
  `<project-path>`锛屽伐浣滃尯閲岀殑 `CampusAI` 鏄簮鐮佸浠姐€?- **妯℃嫙鍣?鐪熸満涓嶈兘濉?127.0.0.1**锛氶偅鎸囩殑鏄澶囪嚜宸憋紝瑕佸～鐢佃剳鐨勫眬鍩熺綉 IP锛?  涓旀墜鏈轰笌鐢佃剳鍦ㄥ悓涓€缃戠粶銆侀槻鐏鏀捐 8787 绔彛銆?- **鏄庢枃 HTTP**锛欻armonyOS 榛樿鍏佽鏄庢枃 HTTP锛坄cleartextTrafficPermitted` 榛樿 true锛夛紝
  鎵€浠?`http://鐢佃剳IP:8787` 鍙互鐩存帴鐢紱姝ｅ紡浜у搧搴旀敼鐢?HTTPS銆?- **缂栬瘧璀﹀憡**锛欰PI 26 浼氭妸 `router`銆乣promptAction`銆乣AlertDialog`銆乣getContext`
  鏍囦负 deprecated锛堟湰宸ョ▼娌跨敤瀹為獙鎵嬪唽鐨勫啓娉曪級锛屽睘浜庤鍛婏紝涓嶅奖鍝嶇紪璇戝拰杩愯銆?- **鍛戒护琛屾墦鍖呬骇鐗╂槸鏈鍚?HAP**锛歚entry/build/default/outputs/default/entry-default-unsigned.hap`锛?  DevEco 鐐?Run 鏃朵細鑷姩绛惧悕瀹夎銆?
## 浜斻€佸畨鍏ㄨ嚜鏌ワ紙鎻愪氦鍓嶏級

```powershell
# 宸ョ▼鍐呬笉搴斿嚭鐜颁换浣曞瘑閽?Select-String -Path .\entry\src\main\ets\*.ets -Pattern "sk-|Bearer " -Recurse
```

瀵嗛挜鍙斁鍦ㄧ數鑴戠殑鐜鍙橀噺锛堜唬鐞嗘ā寮忥級鎴栬缃〉杩愯鏃惰緭鍏ワ紙鐩磋繛妯″紡锛夛紱
鑱婂ぉ璁板綍鍙繚瀛樺湪鏈満锛屽彲闅忔椂鍦ㄨ缃〉娓呴櫎銆?
