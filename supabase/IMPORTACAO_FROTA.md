# Importação da frota

Os cadastros das três planilhas foram convertidos para a migration `022_seed_frota_importada.sql`.

## Resultado

- 932 transportadoras (3 complementadas a partir do proprietário do veículo)
- 1165 motoristas (165 complementados a partir da planilha de veículos; 0 códigos reconciliados pelo nome)
- 999 veículos (976 ativos e 23 inativos)
- 82 conjuntos cavalo–reboque importados com associação inequívoca pelo motorista
- 89 grupos deixados pendentes por ambiguidade
- 1 registro de teste descartado: MAN9999 / TESTE SIMP / 5.000.000 L

## Critério dos vínculos

A planilha de veículos não possui uma coluna direta relacionando reboque e cavalo. O vínculo automático foi criado apenas quando um motorista ativo aparece em exatamente um cavalo e em um ou dois reboques ativos. Grupos fora desse critério precisam de confirmação manual.

## Vínculos pendentes

| Código do motorista | Motorista | Motivo | Cavalos candidatos | Reboques candidatos |
|---:|---|---|---|---|
| 754 | ALAN MATOS DOS SANTOS | nenhum cavalo identificado | — | JQA6058 |
| 792 | WELITON CARLOS MOURA BARRETO | nenhum cavalo identificado | — | JRL4E70, JRL5F24 |
| 854 | PABLO BRITO PEREIRA | nenhum cavalo identificado | — | PLN5D61 |
| 875 | RODRIGO MIRANDA DE ANDRADE | nenhum cavalo identificado | — | JRR3B85, JRR8C42 |
| 877 | LINDOMAR JESUS DE OLIVEIRA | nenhum cavalo identificado | — | PLO0E66 |
| 885 | EDUARDO DE JESUS SANTOS | 2 cavalos possíveis | NTR0G02, PLN2B46 | JSM0909, PLG9203, JSM5956 |
| 890 | ERLON COELHO DE JESUS | nenhum cavalo identificado | — | JSZ5541 |
| 894 | ANTONIO GILVAN DANTAS DE ANDRADE | 2 cavalos possíveis | JRL3A78, OZU7I76 | OUQ3H00 |
| 994 | JOSE EVANGELINO DO NASCIMENTO BARRETO | nenhum cavalo identificado | — | PLE1628 |
| 1019 | JOELSON SANTOS DA SILVA | nenhum cavalo identificado | — | PLE7969 |
| 1022 | LUNILSON SOUZA BEZERRA | nenhum cavalo identificado | — | PLF4101 |
| 1208 | ERNANE SANTANA DE MATOS | nenhum cavalo identificado | — | PLF2056 |
| 1272 | GILBERTO TEIXEIRA BRITO | 2 cavalos possíveis | OZK0556, KOR9B78 | CZC3017 |
| 1481 | GEOVANE MESSIAS DE JESUS | nenhum cavalo identificado | — | NTN6390 |
| 1582 | ANTONIO ERIVAN RODRIGUES DE LIMA | nenhum cavalo identificado | — | OUR1769, OUR5304 |
| 1665 | GENIVALDO MESSIAS DE JESUS | nenhum cavalo identificado | — | OLB7D58 |
| 1744 | NOEL PEREIRA DE OLIVEIRA | nenhum cavalo identificado | — | JQI6356, JQI6357 |
| 1745 | MARCOS RODRIGUES DOS SANTOS | 2 cavalos possíveis | MFK1985, ONO2975 | MWN9744, MWN9754 |
| 1750 | JURANDIR ALMEIDA CRISPIM | nenhum cavalo identificado | — | MSR9073 |
| 1787 | ROBEVANIO DE JESUS SANTOS | 2 cavalos possíveis | OUZ1154, PLY7F03 | PLH8560, PLH5423 |
| 1794 | GILDO DE SOUZA SILVA | 4 reboques possíveis (o sistema aceita no máximo 2) | PKR2916 | PKW3083, PKW7598, NKY1566, NKY1576 |
| 1817 | CARLOS ALBERTO GONCALVES DOS SANTOS | nenhum cavalo identificado | — | KEI2262, KEH8618 |
| 1938 | VALDOIR GONCALVES DE LIMA | nenhum cavalo identificado | — | OMM4815, OMM4805 |
| 1952 | ITAMAR GONCALVES DO NASCIMENTO | nenhum cavalo identificado | — | NZV4596, NZV1033, PLE6677, PLE3945 |
| 1957 | CALIXTO TELES DOS REIS JUNIOR | nenhum cavalo identificado | — | JQA2162, JQA2164 |
| 1958 | REGINALDO BASTOS DOS SANTOS | nenhum cavalo identificado | — | JOR4812 |
| 1981 | EUVALDO BARBOSA DE SOUZA JUNIOR | 3 cavalos possíveis | PKN7682, NTM9565, NZV0136 | JRD9686, JRD4284, JPU8076, JPU8075, JQT6447, JQT6448, JQI6447, JOM5431, JOM5103 |
| 1989 | GERALDO JACINTO DE SANTANA | nenhum cavalo identificado | — | JSK0749, JSK9100, NYW8784, NYW0931 |
| 1990 | GENIVAL DE ARAUJO ALMEIDA | nenhum cavalo identificado | — | PKN3836, PKN5400 |
| 2015 | JOAO PEDRO GAMA REIS | nenhum cavalo identificado | — | OUY6466, OUY4327 |
| 2019 | ANTONIO RAIMUNDO MOREIRA BRITO | nenhum cavalo identificado | — | DBL6961, DBL6962 |
| 2021 | JADYSON JORGE SOUZA CARDOSO | 2 cavalos possíveis | JSL0874, JSL4548 | JSK3783, JSK5975 |
| 2030 | DANIEL LUIZ RAMOS COUTO | 2 cavalos possíveis | JMG8687, NTJ2049 | NTJ9260 |
| 2060 | NICOLAS SANTOS DA SILVA | 2 cavalos possíveis | NYP4351, JSM1740 | MQJ5394 |
| 2219 | ALDEMI BARBOZA DIAS | 4 reboques possíveis (o sistema aceita no máximo 2) | QPY3766 | PWW9192, PWW9184, KIW8851, KIW8821 |
| 2248 | GABRIEL DIAS DE ALMEIDA | nenhum cavalo identificado | — | ONY4B34, ONY4B64 |
| 2260 | JOSE BATISTA SANTOS DA SILVA | nenhum cavalo identificado | — | MWT7703, MWX8426 |
| 2277 | DILSON NUNES DE OLIVEIRA | nenhum cavalo identificado | — | OMS2238, OMT2988 |
| 2303 | ARI RUDI DE OLIVEIRA | nenhum cavalo identificado | — | PKD4I09 |
| 2340 | CLOVIS SOUZA SILVA | nenhum cavalo identificado | — | KJS4332 |
| 2365 | JOSE FRANCISCO DA SILVA | nenhum cavalo identificado | — | DAH4A12 |
| 2422 | MARCELO MOREIRA DOS ANJOS | nenhum cavalo identificado | — | ONU2136, ONU2126 |
| 2466 | EDINEI SILVA BARBOSA | nenhum cavalo identificado | — | PQC1741, PQC1751 |
| 2467 | PEDRO FERNANDES MENDES | nenhum cavalo identificado | — | CUD7H03, CUD7H02 |
| 2596 | ALFREDO PIRES MIRANDA | nenhum cavalo identificado | — | PQN9175, PQN9195 |
| 2639 | GEORGE OLIVEIRA RODRIGUES | nenhum cavalo identificado | — | JSH4F21, JSH0D28 |
| 2748 | MAGNO SOUTO REIS | 2 cavalos possíveis | PZH8B94, QUT6167 | BUS6103, BUS6104, BUS5523, ASE2770, ASE2070 |
| 2805 | RENATO CARLOS CONCEICAO DE SANTANA | nenhum cavalo identificado | — | JQS0409 |
| 3009 | GERVANE FRANCISCO DE OLIVEIRA | nenhum cavalo identificado | — | PRW2798, PRW2818 |
| 3010 | FRANCISCO ITAMAR SILVA DOS SANTOS | nenhum cavalo identificado | — | QGR7515, QGR7415 |
| 3011 | DIURIVE CALDAS DE ABREU JUNIOR | nenhum cavalo identificado | — | PLL1I12 |
| 3037 | EDJALMA OLIVEIRA DE LIMA | nenhum cavalo identificado | — | NVX4234, NVX4254 |
| 3059 | ADAO FRANCISCO ALVES | nenhum cavalo identificado | — | NWI0912, NWI0902 |
| 3123 | CHARLES BORGES GONCALVES | nenhum cavalo identificado | — | DBB1535 |
| 3124 | MARCELO HENRIQUE DA SILVA | nenhum cavalo identificado | — | PLY9E58, PLY2I86 |
| 3143 | VALDELINO NASCIMENTO DA SILVA | nenhum cavalo identificado | — | JLJ7203 |
| 3149 | BERNARDO LUIZ DA CONCEICAO | nenhum cavalo identificado | — | MTK2893, MTK2904 |
| 3171 | WESLEY LEITE | nenhum cavalo identificado | — | CYB2114, CYB2104 |
| 3198 | OCRIDALINO NUNES DO REGO | nenhum cavalo identificado | — | NTN0188, NTN6946 |
| 3203 | SINVAL OLIVEIRA SANTOS | nenhum cavalo identificado | — | JQL3326, JQL3327, HSJ7432, HSJ7431 |
| 3207 | FREDERICO WANDERLEY MONTEIRO | nenhum cavalo identificado | — | KAF8949, KAF8959 |
| 3227 | JASON BATISTA DOS SANTOS JUNIOR | nenhum cavalo identificado | — | JLR6725 |
| 3230 | RONIEL PEREIRA DE SOUZA | nenhum cavalo identificado | — | PRQ6794, PRQ6784 |
| 3609 | JOLMAR RENATO DE FREITAS | nenhum cavalo identificado | — | PRL7G18 |
| 3612 | MAURO DOS SANTOS PINHO | nenhum cavalo identificado | — | JOM4243 |
| 3663 | JENILSON DE JESUS SANTOS | 2 cavalos possíveis | JMD4306, NYW0667 | JMP4976 |
| 3835 | FAGNER GANDRA LUIZ DO NASCIMENTO | nenhum cavalo identificado | — | PLZ8E62 |
| 4080 | ROQUENEI GOMES OLIVEIRA | nenhum cavalo identificado | — | PEU6H75 |
| 4920 | NIVALDO JOSE DA SILVA | nenhum cavalo identificado | — | QYH2C51, QYH2D31 |
| 4938 | ADAO MANOEL CONCEICAO DOS SANTOS | nenhum cavalo identificado | — | JRH2752, JRG7676 |
| 5042 | AUDILEIDE CARDOSO PEREIRA | nenhum cavalo identificado | — | RCO4I62 |
| 5100 | IVAN SANTANA DOS SANTOS | nenhum cavalo identificado | — | JQA6049 |
| 5291 | JOEL DA SILVA | nenhum cavalo identificado | — | GVQ9773, GVQ9772 |
| 5738 | PALMIRENO COELHO PORTO | nenhum cavalo identificado | — | NWH1714 |
| 6843 | FELIPE SOUZA GOMES | nenhum cavalo identificado | — | KEM1407, KEM1387 |
| 7101 | JEFERSON JOSE VENANCIO | nenhum cavalo identificado | — | JRD2070, JRD2491 |
| 7479 | MARCUS PAULO PIRES | nenhum cavalo identificado | — | JOK8J27, JOK8J26 |
| 7906 | JANDEIVAN NELSON DE SOUSA | nenhum cavalo identificado | — | ONN3H85, ONN3J45 |
| 8026 | ODIELO RODRIGUES LOPES | nenhum cavalo identificado | — | PLZ1H79 |
| 8160 | DANIEL LUIZ ROSTROCK | nenhum cavalo identificado | — | HLY1064, HLY1066 |
| 8951 | RENATO SOUZA SENA | nenhum cavalo identificado | — | OKL2586 |
| 9184 | JOSE SOARES VALENCA FILHO | nenhum cavalo identificado | — | PLT4E59, PLT2A39 |
| 10200 | ROBERTO ANGELI | nenhum cavalo identificado | — | PLI2449 |
| 10416 | WILTON SANTOS DE MACEDO | nenhum cavalo identificado | — | NYT5C05 |
| 10417 | EDNALDO DA ROCHA SOUZA | 3 reboques possíveis (o sistema aceita no máximo 2) | PLJ7080 | PKJ5J06, PLK7080, PLM7080 |
| 10728 | THIAGO DOS REIS SANTOS | nenhum cavalo identificado | — | OZR0192 |
| 10776 | ELANDRO DA SILVA MIRANDA | nenhum cavalo identificado | — | OUS3444 |
| 10825 | MARCIO BARBOSA DOS SANTOS | nenhum cavalo identificado | — | JSI8C45 |
| 11174 | EMERSON JOSE AMARO DA SILVA | nenhum cavalo identificado | — | PLW3A95, PLW3J91 |
