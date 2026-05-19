# JobEscrow Sistem Tasarimi

## 1) Amac
Bu sistem, freelancer-client is akisini zincir uzerinde guvenli sekilde yonetir.
Uc temel problem cozulur:
- Odeme guveni (Escrow)
- Anlasmazlikta topluluk karari (DAO hakem oylamasi)
- Dogrulanabilir kimlik ve itibar (DID benzeri sertifika + reputation)

## 2) Bilesenler
### 2.1 On-chain bilesen
- JobEscrow kontrati
- Is olusturma, fonlama, teslim, onay
- Dispute acma ve juror oylamasi
- Credential issuer kayitlari
- Freelancer reputation sayaci
- DAO bagis hazinesi ve harcama teklifleri

### 2.2 Off-chain bilesen
- metadataHash ve proofUri IPFS/Arweave gibi depolama katmanina isaret eder
- Frontend (dApp) kullanicinin is adimlarini cagirir
- Indexer (opsiyonel) eventlerden dashboard cikarir

## 3) Veri Modeli
### 3.1 Job
- client
- freelancer
- amount
- status
- metadataHash
- proofUri

### 3.2 SpendProposal
- proposer
- recipient
- amount
- yesVotes
- noVotes
- deadline
- executed
- purposeHash

## 4) Durum Makinesi
### 4.1 Is akisi
- Created -> Funded -> Submitted -> Approved
- Created/Funded/Submitted durumlarindan dispute acilabilir
- Dispute sonucu:
  - ResolvedToFreelancer (odeme freelancera)
  - ResolvedToClient (iade cliente)

### 4.2 Treasury akisi
- DonationReceived ile hazineye giris
- SpendProposalCreated ile harcama teklifi
- Juror oylamasi
- Kabul edilirse SpendProposalExecuted

## 5) Roller ve Yetkiler
- Admin:
  - Juror ekleme/silme
  - Credential issuer tanimlama
- Juror:
  - Dispute oylamasi
  - Hazine harcama tekliflerinde oy
- Client:
  - Is acma, fonlama, normal kosulda onay
- Freelancer:
  - Is teslimi
- Credential Issuer:
  - Kullanici credential kaydi guncelleme

## 6) Guvenlik Tasarimi
- Reentrancy kilidi var
- Effect once, external call sonra prensibi uygulanir
- Yetki kontrolleri tum kritik fonksiyonlarda var
- Zaman penceresi ile oylama suresi sinirli
- Escrow kilitli tutar toplam takip edilir

## 7) Is Kurallari
- Is sadece client tarafindan fonlanir
- Fon girmeden teslim olmaz
- Teslim gelmeden normal onay olmaz
- Dispute oylamasi bitmeden finalize olmaz
- Harcama teklifi oy cogu yoksa execute edilmez

## 8) DID ve Reputation Tasarimi
### 8.1 DID benzeri dogrulama
- Issuer, kullanici + credential hash kaydi yazar
- Diger taraflar hasCredential ile anlik dogrular

### 8.2 Reputation
- Basarili kapanan her iste freelancer sayaci artar
- Bu sayac canAccessJob ile min kosul kontrolunde kullanilir
- Ornek: min 10 basarili is kosulu

## 9) Event Tabanli Seffaflik
Eventler dashboard ve denetim icin ana veri kaynagidir:
- JobCreated, JobFunded, WorkSubmitted, WorkApproved
- DisputeRaised, DisputeVoted, DisputeFinalized
- DonationReceived, SpendProposalCreated, SpendProposalVoted, SpendProposalExecuted
- CredentialSet

## 10) UI Tasarim Ciktilari (Hizli Wireframe)
- Sayfa 1: Is Olustur/Fonla
  - Freelancer adresi, metadata hash, fon butonu
- Sayfa 2: Teslim ve Onay
  - Proof URI girisi, onay/dispute butonlari
- Sayfa 3: DAO Paneli
  - Aktif dispute listesi, oy verme kartlari
- Sayfa 4: Treasury Paneli
  - Bagis gecmisi, teklif olusturma, teklif oylama
- Sayfa 5: Profil ve Itibar
  - Basarili is sayisi, credential dogrulama sonucu

## 11) KPI ve Demo Metikleri
- Ortalama dispute cozum suresi
- Basarili odeme oranı
- Toplam bagis ve onayli harcama oranı
- Reputation esigini gecen freelancer sayisi

## 12) Yol Haritasi
- V1: Temel escrow + dispute + treasury
- V1.1: Snapshot benzeri off-chain oy imzasi entegrasyonu
- V1.2: Soulbound credential NFT ile DID guclendirme
- V2: Zincirler arasi kimlik ve reputation tasinabilirligi
