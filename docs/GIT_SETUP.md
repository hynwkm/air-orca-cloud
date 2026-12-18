# Git & GitHub 팀 작업 시작 가이드

## 1. 초기 설정 및 Clone

```bash
git config --global user.name "본인 이름"
git config --global user.email "GitHub 이메일"
git config --global push.autoSetupRemote true
```

확인:

```bash
git config user.name
git config user.email
```

저장소 내려받기 및 열기:

```bash
git clone [https://github.com/hynwkm/air-orca-cloud.git](https://github.com/hynwkm/air-orca-cloud.git)
cd air-orca-cloud
code .
```

## 2. 브랜치 작업 (`main` 직접 작업 금지)

```bash
git checkout main
git pull
git checkout -b 브랜치이름
```

기존 브랜치 이동 / 확인:

```bash
git checkout 브랜치이름
git branch
```

## 3. 커밋 및 Push

```bash
git add .
git commit -m "커밋 메시지"
git push
```

## 4. 최신 `main` 반영하기

```bash
git checkout main
git pull
git checkout 브랜치이름
git merge main
```

## 5. Pull Request 및 병합 후 정리

1. 작업 브랜치에서 `git push` 후 GitHub에서 **New pull request** 생성 (`base: main` ← `compare: 브랜치이름`).
2. 팀원 리뷰 **Merge pull request** 진행.
3. 병합 완료 후 로컬 `main` 동기화:

```bash
git checkout main
git pull
```

---

## 명령어 요약

| 명령어                                       | 기능                                  |
| -------------------------------------------- | ------------------------------------- |
| `git config --global user.name / user.email` | 작성자 이름/이메일 설정               |
| `git clone URL`                              | 저장소 복제                           |
| `git branch`                                 | 브랜치 목록 확인                      |
| `git checkout -b 이름`                       | 브랜치 생성 및 이동                   |
| `git checkout 이름`                          | 브랜치 이동                           |
| `git add .`                                  | 변경 파일 스테이징                    |
| `git commit -m "메시지"`                     | 커밋 기록                             |
| `git push`                                   | 원격 브랜치로 업로드                  |
| `git pull`                                   | 원격 변경 사항 가져오기               |
| `git merge main`                             | `main` 변경 사항을 현재 브랜치에 병합 |
