# 달려라 하나니 (SkyDash)

로블록스 러닝 레이스 게임입니다.

## 폴더 구성
- `place.rbxl`: Studio에서 바로 열 수 있는 플레이스 파일 (맵·로비 포함 전체)
- `src/`: 게임 스크립트 원본 (Studio 탐색기 구조 그대로)
  - `*.server.lua` = Script, `*.client.lua` = LocalScript, `*.lua` = ModuleScript

## 주요 기능
- 스피드전 / 아이템전 / 경쟁전(LoL 방식 MMR·티어, 주간 티어 보상)
- 드리프트(커브에서 미끄러지듯 꺾기), 2단 점프 덤블링, 부스트, 슬라이드
- 몬스터·보스, 실내/야외/회전 맵
- 코인 경제: 상점(점프·신발·부스트·트레일·펫), 런닝머신 4종(걸음당 1/5/15/50 코인)
- 라스베이거스 스피어 스타일 돔 로비
- 로벅스 코인 충전(개발자 상품 ID 설정 필요)

## 출시 전 설정
1. `ReplicatedStorage/RunnerShared/ShopCatalog`의 `CoinPacks[].productId`에 개발자 상품 ID 입력
2. 같은 파일의 `DEV_UNLIMITED = false` (제작자 무제한 코인 끄기)
3. 게임 설정 → 보안 → Studio API 접근 허용 (데이터 저장)

## 참고
`place.rbxl`은 Config의 `CORNER_SLIP` 설정이 추가되기 직전 저장본입니다. `src/`가 최신입니다.
