# 도트 작업 안내

게임 화면은 지금 층 복도를 옆에서 본 횡스크롤입니다. 세계는 392×96 도트이고, 그중 가로 180칸을 3배로 키워 보여줍니다 (휴대폰에서는 6배 안팎). 모든 그림은 이 도트 기준으로 그립니다.

복도 배치 (x): 0~24 아래층 계단 문, 30~104와 108~182 매장 두 칸 (윗줄 y 30), 172~210 사수, 220~228 수리 담당, 224~256 바리케이드, 256~370 좀비 길, 372~ 위층 에스컬레이터. 발끝은 y 86 부근, 바닥선은 y 62.

## 폴더

| 폴더 | 내용 |
| --- | --- |
| `src/` | Aseprite 작업 파일(`.aseprite`). 크기, 프레임 수, 애니메이션 태그가 미리 잡혀 있어요. 열어서 그 위에 그리면 됩니다 |
| `export/` | 게임이 읽는 파일. 작업 파일 하나당 `PNG` 한 장과 `JSON` 하나 |
| `palette/deadmall.gpl` | 게임 팔레트 80색. Aseprite 팔레트 메뉴 > Load Palette 로 불러옵니다 |

지금 들어 있는 그림은 2차 도트 그림입니다.

- 생존자, 좀비, 매장 12개, 배경: 제미나이로 만든 큰 그림(`reference/gemini/`)을 `tools/import_gemini.py` 가 게임 크기로 줄여 만들었습니다. 캐릭터는 칸마다 가장 흔한 색을 골라 또렷하게, 매장과 배경은 칸 평균으로 부드럽게 줄였고, 모두 80색 팔레트로 맞췄어요.
- 바리케이드: 횡스크롤 옆모습으로 새로 그림 (`tools/draw_barricade.py`).
- 셔터, 화염, 헬기, 아이콘: 1차 그림 그대로 (`tools/draw_art.py`).

같은 내용이 `src/` 의 Aseprite 파일에도 들어 있어요. Aseprite에서 고쳐 내보내면 게임이 바로 그 그림을 씁니다. Aseprite에서 고친 뒤에는 위 두 스크립트를 다시 돌리지 마세요 (덮어씀). `draw_art.py` 는 이름을 붙여 일부만 다시 만들 수 있어요 (`python3 tools/draw_art.py shutter fx heli icon`).

제미나이 그림을 새로 받았다면 `python3 tools/import_gemini.py --clean <받은 폴더>` 로 오른쪽 아래 별 표시를 지운 뒤 `python3 tools/import_gemini.py` 를 실행합니다. 받은 그림의 칸 배치가 지금과 같아야 해요 (생존자 4줄×11칸, 좀비 5줄, 매장 4×4, 배경 한 장).

## 그린 다음 내보내기

Aseprite에서 **File > Export Sprite Sheet** 를 열고 아래처럼 맞춥니다. 한 번 맞춰 두면 Aseprite가 파일마다 기억합니다.

- Layout: **Sheet Type = Horizontal Strip**
- Output: **Output File** 체크, `art/export/<파일 이름>.png`
- Output: **JSON Data** 체크, `art/export/<파일 이름>.json`, 형식 **Array**, **Tags** 체크
- 파일 이름은 작업 파일과 같게 (예: `survivor_cook.aseprite` → `survivor_cook.png`, `survivor_cook.json`)

여러 파일을 한 번에 내보내려면 `art/export_all.sh` (맥) 또는 `art/export_all.bat` (윈도우)를 실행하세요. Aseprite가 설치된 경로가 다르면 스크립트 맨 위의 경로만 고치면 됩니다.

Godot 프로젝트를 열면 바뀐 PNG를 자동으로 다시 가져옵니다. 별도 플러그인은 필요 없어요.

## 규칙

- 프레임 크기와 태그 이름은 아래 표와 같게 유지합니다. 크기를 바꾸면 화면 배치가 어긋나요.
- 배경은 투명. 캐릭터 발끝은 프레임 맨 아래 줄에 닿게 그립니다.
- 프레임 시간(ms)은 Aseprite에서 자유롭게 바꿔도 게임에 그대로 반영됩니다.
- 표현 수위는 13세 이용가: 피는 작은 빨간 점 정도, 신체 훼손 없음.
- 실존 브랜드, 로고, 영화 속 인물이나 장면은 그리지 않습니다.

## 에셋 목록 (30개)

### 생존자 (16×16, 직업별 4개)

발 가운데가 프레임 x 7에 오게 그립니다 (오른쪽은 총구 자리). 게임은 발 가운데를 기준으로 놓아요.

| 파일 | 태그 (프레임 수) | 쓰이는 곳 |
| --- | --- | --- |
| `survivor_cook` | idle (2), work (4), shoot (2), repair (2) | 요리사. 흰 앞치마 |
| `survivor_mech` | 〃 | 정비공. 파란 작업복 |
| `survivor_medic` | 〃 | 의무병. 청록 옷 |
| `survivor_gunner` | 〃 | 사수. 주황 조끼 |

idle은 대기, work는 매장에서 일하기, shoot는 옥상 사격, repair는 바리케이드 수리입니다.

### 좀비 (태그: walk (4), attack (2))

| 파일 | 크기 | 특징 |
| --- | --- | --- |
| `zombie_normal` | 20×20 | 일반 |
| `zombie_runner` | 20×20 | 러너. 마르고 빠른 느낌 |
| `zombie_brute` | 28×24 | 덩치. 크고 느림 |
| `zombie_screamer` | 20×20 | 비명꾼. 입을 크게 벌림 |
| `zombie_boss` | 34×30 | 보스 |

좀비는 오른쪽을 보고, 발끝이 맨 아래 줄에 닿습니다.

### 매장 (74×32)

| 파일 | 태그 | 쓰이는 곳 |
| --- | --- | --- |
| `shop_mart`, `shop_hardware`, `shop_pharmacy`, `shop_clothing`, `shop_sports`, `shop_electro`, `shop_foodcourt`, `shop_cinema`, `shop_office`, `shop_security` | open (2) | 연 매장 내부. 위쪽 12줄은 게임이 매장 이름을 쓰는 자리라 어둡게 비워 둡니다 |
| `shop_closed` | 없음 (1) | 아직 안 연 매장. 내려간 셔터 |
| `shop_occupied` | idle (2) | 좀비가 점령한 위층 매장 |

### 배경과 효과

| 파일 | 크기 | 태그 / 프레임 | 쓰이는 곳 |
| --- | --- | --- | --- |
| `mall_bg` | 270×240 | 1 | 몰 단면 전체 그림. 지금은 옥상 화면(옥상에 닿았을 때)에서 위쪽만 잘라 씁니다. 옥상 광고판(x 180~242)에 게임이 "DEAD MALL" 을 쓰고, 헬기는 헬기장(x 100~167)에 내립니다 |
| `barricade` | 32×22 | 4프레임: 멀쩡, 금 감, 부서짐, 무너짐 | 복도 방어선. 옆모습: 모래주머니, 각목을 X자로 댄 문짝, 쇼핑 카트. 내구도에 따라 프레임을 고르고, 바닥이 발끝 줄에 닿습니다. `tools/draw_barricade.py` |
| `shutter` | 26×14 | 1 | 셔터 스킬 |
| `fx_fire` | 24×16 | burn (6) | 화염병 스킬 |
| `heli` | 40×16 | fly (2) | 옥상 도달 후 헬기 |
| `icon_food`, `icon_scrap`, `icon_meds`, `icon_hope` | 12×12 | 1 | 자원 아이콘 (화면 위쪽, 다음 작업에서 연결) |

## 그리는 순서 추천

1. `survivor_*` 4개와 `zombie_normal`: 화면에 가장 많이 보입니다.
2. `mall_bg`, `shop_mart`, `shop_hardware`, `shop_closed`, `shop_occupied`, `barricade`: 첫 10분 동안 보이는 화면이 완성됩니다.
3. 나머지 좀비, 2층 이상 매장, 효과, 아이콘.

## 임시 그림 다시 만들기

`python3 tools/make_placeholders.py` 를 실행하면 빠진 파일의 임시 그림을 다시 만듭니다. 직접 그린 파일(내보낸 PNG가 임시 그림과 다른 파일)은 건드리지 않아요. 모두 처음 상태로 되돌리려면 `--force` 를 붙입니다.
