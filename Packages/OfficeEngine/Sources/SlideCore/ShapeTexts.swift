/// The shapes themselves: name | numbers | formulas | outlines | text. See `ShapePresets`.
enum ShapeTexts {
    static let all: [String] = [
        """
        rect |  |  | M l t L r t r b l b Z | l t r b
        """,
        """
        line |  |  | none M l t L r b | l t r b
        """,
        """
        corner2 |  |  | none M l t L r t r b | l t r b
        """,
        """
        bentConnector3 | adj1 50000 | x1 */ w adj1 100000 | none M l t L x1 t x1 b r b | l t r b
        """,
        """
        bentConnector4 | adj1 50000 adj2 50000 | x1 */ w adj1 100000; y2 */ h adj2 100000 | none M l t L x1 t x1 y2 r \
        y2 r b | l t r b
        """,
        """
        bentConnector5 | adj1 50000 adj2 50000 adj3 50000 | x1 */ w adj1 100000; y2 */ h adj2 100000; x3 */ w adj3 \
        100000 | none M l t L x1 t x1 y2 x3 y2 x3 b r b | l t r b
        """,
        """
        curvedConnector2 |  |  | none M l t C wd2 t r hd2 r b | l t r b
        """,
        """
        curvedConnector3 | adj1 50000 | x2 */ w adj1 100000; x1 +/ l x2 2; x3 +/ r x2 2; y3 */ h 3 4 | none M l t C \
        x1 t x2 hd4 x2 vc C x2 y3 x3 b r b | l t r b
        """,
        """
        ellipse |  | idx cos wd2 2700000; idy sin hd2 2700000; il +- hc 0 idx; ir +- hc idx 0; it +- vc 0 idy; ib +- \
        vc idy 0 | M l vc A wd2 hd2 cd2 cd4 A wd2 hd2 3cd4 cd4 A wd2 hd2 0 cd4 A wd2 hd2 cd4 cd4 Z | il it ir ib
        """,
        """
        roundRect | adj 16667 | a pin 0 adj 50000; x1 */ ss a 100000; x2 +- r 0 x1; y2 +- b 0 x1; il */ x1 29289 \
        100000; ir +- r 0 il; ib +- b 0 il | M l x1 A x1 x1 cd2 cd4 L x2 t A x1 x1 3cd4 cd4 L r y2 A x1 x1 0 cd4 L x1 \
        b A x1 x1 cd4 cd4 Z | il il ir ib
        """,
        """
        triangle | adj 50000 | a pin 0 adj 100000; x1 */ w a 200000; x2 */ w a 100000; x3 +- x1 wd2 0 | M l b L x2 t \
        r b Z | x1 vc x3 b
        """,
        """
        rtTriangle |  | it */ h 7 12; ir */ w 7 12; ib */ h 11 12 | M l b L l t r b Z | wd12 it ir ib
        """,
        """
        parallelogram | adj 25000 | maxAdj */ 100000 w ss; a pin 0 adj maxAdj; x2 */ ss a 100000; x5 +- r 0 x2; q1 */ \
        5 a maxAdj; q2 +/ 1 q1 12; il */ q2 w 1; it */ q2 h 1; ir +- r 0 il; ib +- b 0 it | M l b L x2 t r t x5 b Z | \
        il it ir ib
        """,
        """
        trapezoid | adj 25000 | maxAdj */ 50000 w ss; a pin 0 adj maxAdj; x2 */ ss a 100000; x3 +- r 0 x2; il */ wd3 \
        a maxAdj; it */ hd3 a maxAdj; ir +- r 0 il | M l b L x2 t x3 t r b Z | il it ir b
        """,
        """
        diamond |  | ir */ w 3 4; ib */ h 3 4 | M l vc L hc t r vc hc b Z | wd4 hd4 ir ib
        """,
        """
        pentagon | hf 105146 vf 110557 | swd2 */ wd2 hf 100000; shd2 */ hd2 vf 100000; svc */ vc vf 100000; dx1 cos \
        swd2 1080000; dx2 cos swd2 18360000; dy1 sin shd2 1080000; dy2 sin shd2 18360000; x1 +- hc 0 dx1; x2 +- hc 0 \
        dx2; x3 +- hc dx2 0; x4 +- hc dx1 0; y1 +- svc 0 dy1; y2 +- svc 0 dy2; it */ y1 dx2 dx1 | M x1 y1 L hc t x4 \
        y1 x3 y2 x2 y2 Z | x2 it x3 y2
        """,
        """
        hexagon | adj 25000 vf 115470 | maxAdj */ 50000 w ss; a pin 0 adj maxAdj; shd2 */ hd2 vf 100000; x1 */ ss a \
        100000; x2 +- r 0 x1; dy1 sin shd2 3600000; y1 +- vc 0 dy1; y2 +- vc dy1 0; q1 */ maxAdj -1 2; q2 +- a q1 0; \
        q3 ?: q2 4 2; q4 ?: q2 3 2; q5 ?: q2 q1 0; q6 +/ a q5 q1; q7 */ q6 q4 -1; q8 +- q3 q7 0; il */ w q8 24; it */ \
        h q8 24; ir +- r 0 il; ib +- b 0 it | M l vc L x1 y1 x2 y1 r vc x2 y2 x1 y2 Z | il it ir ib
        """,
        """
        octagon | adj 29289 | a pin 0 adj 50000; x1 */ ss a 100000; x2 +- r 0 x1; y2 +- b 0 x1; il */ x1 1 2; ir +- r \
        0 il; ib +- b 0 il | M l x1 L x1 t x2 t r x1 r y2 x2 b x1 b l y2 Z | il il ir ib
        """,
        """
        plus | adj 25000 | a pin 0 adj 50000; x1 */ ss a 100000; x2 +- r 0 x1; y2 +- b 0 x1; d +- w 0 h; il ?: d l \
        x1; ir ?: d r x2; it ?: d x1 t; ib ?: d y2 b | M l x1 L x1 x1 x1 t x2 t x2 x1 r x1 r y2 x2 y2 x2 b x1 b x1 y2 \
        l y2 Z | il it ir ib
        """,
        """
        star4 | adj 12500 | a pin 0 adj 50000; iwd2 */ wd2 a 50000; ihd2 */ hd2 a 50000; sdx cos iwd2 2700000; sdy \
        sin ihd2 2700000; sx1 +- hc 0 sdx; sx2 +- hc sdx 0; sy1 +- vc 0 sdy; sy2 +- vc sdy 0 | M l vc L sx1 sy1 hc t \
        sx2 sy1 r vc sx2 sy2 hc b sx1 sy2 Z | sx1 sy1 sx2 sy2
        """,
        """
        star5 | adj 19098 hf 105146 vf 110557 | a pin 0 adj 50000; swd2 */ wd2 hf 100000; shd2 */ hd2 vf 100000; svc \
        */ vc vf 100000; dx1 cos swd2 1080000; dx2 cos swd2 18360000; dy1 sin shd2 1080000; dy2 sin shd2 18360000; x1 \
        +- hc 0 dx1; x2 +- hc 0 dx2; x3 +- hc dx2 0; x4 +- hc dx1 0; y1 +- svc 0 dy1; y2 +- svc 0 dy2; iwd2 */ swd2 a \
        50000; ihd2 */ shd2 a 50000; sdx1 cos iwd2 20520000; sdx2 cos iwd2 3240000; sdy1 sin ihd2 3240000; sdy2 sin \
        ihd2 20520000; sx1 +- hc 0 sdx1; sx2 +- hc 0 sdx2; sx3 +- hc sdx2 0; sx4 +- hc sdx1 0; sy1 +- svc 0 sdy1; sy2 \
        +- svc 0 sdy2; sy3 +- svc ihd2 0 | M x1 y1 L sx2 sy1 hc t sx3 sy1 x4 y1 sx4 sy2 x3 y2 hc sy3 x2 y2 sx1 sy2 Z \
        | sx1 sy1 sx4 sy3
        """,
        """
        star6 | adj 28868 hf 115470 | a pin 0 adj 50000; swd2 */ wd2 hf 100000; dx1 cos swd2 1800000; x1 +- hc 0 dx1; \
        x2 +- hc dx1 0; y2 +- vc hd4 0; iwd2 */ swd2 a 50000; ihd2 */ hd2 a 50000; sdx2 */ iwd2 1 2; sx1 +- hc 0 \
        iwd2; sx2 +- hc 0 sdx2; sx3 +- hc sdx2 0; sx4 +- hc iwd2 0; sdy1 sin ihd2 3600000; sy1 +- vc 0 sdy1; sy2 +- \
        vc sdy1 0 | M x1 hd4 L sx2 sy1 hc t sx3 sy1 x2 hd4 sx4 vc x2 y2 sx3 sy2 hc b sx2 sy2 x1 y2 sx1 vc Z | sx1 sy1 \
        sx4 sy2
        """,
        """
        star8 | adj 37500 | a pin 0 adj 50000; dx1 cos wd2 2700000; x1 +- hc 0 dx1; x2 +- hc dx1 0; dy1 sin hd2 \
        2700000; y1 +- vc 0 dy1; y2 +- vc dy1 0; iwd2 */ wd2 a 50000; ihd2 */ hd2 a 50000; sdx1 cos iwd2 1350000; \
        sdx2 cos iwd2 4050000; sdy1 sin ihd2 4050000; sdy2 sin ihd2 1350000; sx1 +- hc 0 sdx1; sx2 +- hc 0 sdx2; sx3 \
        +- hc sdx2 0; sx4 +- hc sdx1 0; sy1 +- vc 0 sdy1; sy2 +- vc 0 sdy2; sy3 +- vc sdy2 0; sy4 +- vc sdy1 0 | M l \
        vc L sx1 sy2 x1 y1 sx2 sy1 hc t sx3 sy1 x2 y1 sx4 sy2 r vc sx4 sy3 x2 y2 sx3 sy4 hc b sx2 sy4 x1 y2 sx1 sy3 Z \
        | sx1 sy1 sx4 sy4
        """,
        """
        heart |  | dx1 */ w 49 48; dx2 */ w 10 48; x1 +- hc 0 dx1; x2 +- hc 0 dx2; x3 +- hc dx2 0; x4 +- hc dx1 0; y1 \
        +- t 0 hd3; il */ w 1 6; ir */ w 5 6; ib */ h 2 3 | M hc hd4 C x3 y1 x4 hd4 hc b C x1 hd4 x2 y1 hc hd4 Z | il \
        hd4 ir ib
        """,
        """
        cloud |  | il */ w 2977 21600; it */ h 3262 21600; ir */ w 17087 21600; ib */ h 17337 21600 | size 43200 \
        43200 M 3900 14370 A 6753 9190 -11429249 7426832 A 5333 7267 -8646143 5396714 A 4365 5945 -8748475 5983381 A \
        4857 6595 -7859164 7034504 A 5333 7273 -4722533 6541615 A 6775 9220 -2776035 7816140 A 5785 7867 37501 \
        6842000 A 6752 9215 1347096 6910353 A 7720 10543 3974558 4542661 A 4360 5918 -16496525 8804134 A 4345 5945 \
        -14809710 9151131 Z | il it ir ib
        """,
        """
        lightningBolt |  | il */ w 8757 21600; it */ h 7437 21600; ir */ w 13917 21600; ib */ h 14277 21600 | size \
        21600 21600 M 8472 0 L 12860 6080 11050 6797 16577 12007 14767 12877 21600 21600 10012 14915 12222 13987 5022 \
        9705 7602 8382 0 3890 Z | il it ir ib
        """,
        """
        rightArrow | adj1 50000 adj2 50000 | maxAdj2 */ 100000 w ss; a1 pin 0 adj1 100000; a2 pin 0 adj2 maxAdj2; dx1 \
        */ ss a2 100000; x1 +- r 0 dx1; dy1 */ h a1 200000; y1 +- vc 0 dy1; y2 +- vc dy1 0; dx2 */ y1 dx1 hd2; x2 +- \
        x1 dx2 0 | M l y1 L x1 y1 x1 t r vc x1 b x1 y2 l y2 Z | l y1 x2 y2
        """,
        """
        leftArrow | adj1 50000 adj2 50000 | maxAdj2 */ 100000 w ss; a1 pin 0 adj1 100000; a2 pin 0 adj2 maxAdj2; x2 \
        */ ss a2 100000; dy1 */ h a1 200000; y1 +- vc 0 dy1; y2 +- vc dy1 0; dx1 */ y1 x2 hd2; x1 +- x2 0 dx1 | M l \
        vc L x2 t x2 y1 r y1 r y2 x2 y2 x2 b Z | x1 y1 r y2
        """,
        """
        upArrow | adj1 50000 adj2 50000 | maxAdj2 */ 100000 h ss; a1 pin 0 adj1 100000; a2 pin 0 adj2 maxAdj2; y2 */ \
        ss a2 100000; dx1 */ w a1 200000; x1 +- hc 0 dx1; x2 +- hc dx1 0; dy1 */ x1 y2 wd2; y1 +- y2 0 dy1 | M l y2 L \
        hc t r y2 x2 y2 x2 b x1 b x1 y2 Z | x1 y1 x2 b
        """,
        """
        downArrow | adj1 50000 adj2 50000 | maxAdj2 */ 100000 h ss; a1 pin 0 adj1 100000; a2 pin 0 adj2 maxAdj2; dy1 \
        */ ss a2 100000; y1 +- b 0 dy1; dx1 */ w a1 200000; x1 +- hc 0 dx1; x2 +- hc dx1 0; dy2 */ x1 dy1 wd2; y2 +- \
        y1 dy2 0 | M l y1 L x1 y1 x1 t x2 t x2 y1 r y1 hc b Z | x1 t x2 y2
        """,
        """
        leftRightArrow | adj1 50000 adj2 50000 | maxAdj2 */ 50000 w ss; a1 pin 0 adj1 100000; a2 pin 0 adj2 maxAdj2; \
        x2 */ ss a2 100000; x3 +- r 0 x2; dy */ h a1 200000; y1 +- vc 0 dy; y2 +- vc dy 0; dx1 */ y1 x2 hd2; x1 +- x2 \
        0 dx1; x4 +- x3 dx1 0 | M l vc L x2 t x2 y1 x3 y1 x3 t r vc x3 b x3 y2 x2 y2 x2 b Z | x1 y1 x4 y2
        """,
        """
        upDownArrow | adj1 50000 adj2 50000 | maxAdj2 */ 50000 h ss; a1 pin 0 adj1 100000; a2 pin 0 adj2 maxAdj2; y2 \
        */ ss a2 100000; y3 +- b 0 y2; dx1 */ w a1 200000; x1 +- hc 0 dx1; x2 +- hc dx1 0; dy1 */ x1 y2 wd2; y1 +- y2 \
        0 dy1; y4 +- y3 dy1 0 | M l y2 L hc t r y2 x2 y2 x2 y3 r y3 hc b l y3 x1 y3 x1 y2 Z | x1 y1 x2 y4
        """,
        """
        notchedRightArrow | adj1 50000 adj2 50000 | maxAdj2 */ 100000 w ss; a1 pin 0 adj1 100000; a2 pin 0 adj2 \
        maxAdj2; dx2 */ ss a2 100000; x2 +- r 0 dx2; dy1 */ h a1 200000; y1 +- vc 0 dy1; y2 +- vc dy1 0; x1 */ dy1 \
        dx2 hd2; x3 +- r 0 x1 | M l y1 L x2 y1 x2 t r vc x2 b x2 y2 l y2 x1 vc Z | x1 y1 x3 y2
        """,
        """
        homePlate | adj 50000 | maxAdj */ 100000 w ss; a pin 0 adj maxAdj; dx1 */ ss a 100000; x1 +- r 0 dx1; ir +/ \
        x1 r 2 | M l t L x1 t r vc x1 b l b Z | l t ir b
        """,
        """
        chevron | adj 50000 | maxAdj */ 100000 w ss; a pin 0 adj maxAdj; x1 */ ss a 100000; x2 +- r 0 x1; dx +- x2 0 \
        x1; il ?: dx x1 l; ir ?: dx x2 r | M l t L x2 t r vc x2 b l b x1 vc Z | il t ir b
        """,
        """
        wedgeRectCallout | adj1 -20833 adj2 62500 | dxPos */ w adj1 100000; dyPos */ h adj2 100000; xPos +- hc dxPos \
        0; yPos +- vc dyPos 0; dq */ dxPos h w; ady abs dyPos; adq abs dq; dz +- ady 0 adq; xg1 ?: dxPos 7 2; xg2 ?: \
        dxPos 10 5; x1 */ w xg1 12; x2 */ w xg2 12; yg1 ?: dyPos 7 2; yg2 ?: dyPos 10 5; y1 */ h yg1 12; y2 */ h yg2 \
        12; t1 ?: dxPos l xPos; xl ?: dz l t1; t2 ?: dyPos x1 xPos; xt ?: dz t2 x1; t3 ?: dxPos xPos r; xr ?: dz r \
        t3; t4 ?: dyPos xPos x1; xb ?: dz t4 x1; t5 ?: dxPos y1 yPos; yl ?: dz y1 t5; t6 ?: dyPos t yPos; yt ?: dz t6 \
        t; t7 ?: dxPos yPos y1; yr ?: dz y1 t7; t8 ?: dyPos yPos b; yb ?: dz t8 b | M l t L x1 t xt yt x2 t r t r y1 \
        xr yr r y2 r b x2 b xb yb x1 b l b l y2 xl yl l y1 Z | l t r b
        """,
        """
        wedgeRoundRectCallout | adj1 -20833 adj2 62500 adj3 16667 | dxPos */ w adj1 100000; dyPos */ h adj2 100000; \
        xPos +- hc dxPos 0; yPos +- vc dyPos 0; dq */ dxPos h w; ady abs dyPos; adq abs dq; dz +- ady 0 adq; xg1 ?: \
        dxPos 7 2; xg2 ?: dxPos 10 5; x1 */ w xg1 12; x2 */ w xg2 12; yg1 ?: dyPos 7 2; yg2 ?: dyPos 10 5; y1 */ h \
        yg1 12; y2 */ h yg2 12; t1 ?: dxPos l xPos; xl ?: dz l t1; t2 ?: dyPos x1 xPos; xt ?: dz t2 x1; t3 ?: dxPos \
        xPos r; xr ?: dz r t3; t4 ?: dyPos xPos x1; xb ?: dz t4 x1; t5 ?: dxPos y1 yPos; yl ?: dz y1 t5; t6 ?: dyPos \
        t yPos; yt ?: dz t6 t; t7 ?: dxPos yPos y1; yr ?: dz y1 t7; t8 ?: dyPos yPos b; yb ?: dz t8 b; u1 */ ss adj3 \
        100000; u2 +- r 0 u1; v2 +- b 0 u1; il */ u1 29289 100000; ir +- r 0 il; ib +- b 0 il | M l u1 A u1 u1 cd2 \
        cd4 L x1 t xt yt x2 t u2 t A u1 u1 3cd4 cd4 L r y1 xr yr r y2 r v2 A u1 u1 0 cd4 L x2 b xb yb x1 b u1 b A u1 \
        u1 cd4 cd4 L l y2 xl yl l y1 Z | il il ir ib
        """,
        """
        wedgeEllipseCallout | adj1 -20833 adj2 62500 | dxPos */ w adj1 100000; dyPos */ h adj2 100000; xPos +- hc \
        dxPos 0; yPos +- vc dyPos 0; sdx */ dxPos h 1; sdy */ dyPos w 1; pang at2 sdx sdy; stAng +- pang 660000 0; \
        enAng +- pang 0 660000; dx1 cos wd2 stAng; dy1 sin hd2 stAng; x1 +- hc dx1 0; y1 +- vc dy1 0; dx2 cos wd2 \
        enAng; dy2 sin hd2 enAng; stAng1 at2 dx1 dy1; enAng1 at2 dx2 dy2; sw1 +- enAng1 0 stAng1; sw2 +- sw1 21600000 \
        0; swAng ?: sw1 sw1 sw2; idx cos wd2 2700000; idy sin hd2 2700000; il +- hc 0 idx; ir +- hc idx 0; it +- vc 0 \
        idy; ib +- vc idy 0 | M xPos yPos L x1 y1 A wd2 hd2 stAng1 swAng Z | il it ir ib
        """,
        """
        donut | adj 25000 | a pin 0 adj 50000; dr */ ss a 100000; iwd2 +- wd2 0 dr; ihd2 +- hd2 0 dr; idx cos wd2 \
        2700000; idy sin hd2 2700000; il +- hc 0 idx; ir +- hc idx 0; it +- vc 0 idy; ib +- vc idy 0 | M l vc A wd2 \
        hd2 cd2 cd4 A wd2 hd2 3cd4 cd4 A wd2 hd2 0 cd4 A wd2 hd2 cd4 cd4 Z M dr vc A iwd2 ihd2 cd2 -5400000 A iwd2 \
        ihd2 cd4 -5400000 A iwd2 ihd2 0 -5400000 A iwd2 ihd2 3cd4 -5400000 Z | il it ir ib
        """,
        """
        can | adj 25000 | maxAdj */ 50000 h ss; a pin 0 adj maxAdj; y1 */ ss a 200000; y2 +- y1 y1 0; y3 +- b 0 y1 | \
        noline M l y1 A wd2 y1 cd2 -10800000 L r y3 A wd2 y1 0 cd2 Z/noline lighten M l y1 A wd2 y1 cd2 cd2 A wd2 y1 \
        0 cd2 Z/none M r y1 A wd2 y1 0 cd2 A wd2 y1 cd2 cd2 L r y3 A wd2 y1 0 cd2 L l y1 | l y2 r y3
        """,
        """
        flowChartMagneticDisk |  | y1 */ h 1 6; y2 */ h 1 3; y3 */ h 5 6 | noline M l y1 A wd2 y1 cd2 -10800000 L r \
        y3 A wd2 y1 0 cd2 Z/none M r y1 A wd2 y1 0 cd2 A wd2 y1 cd2 cd2 L r y3 A wd2 y1 0 cd2 L l y1 | l y2 r y3
        """,
        """
        cube | adj 25000 | a pin 0 adj 100000; y1 */ ss a 100000; y4 +- b 0 y1; x4 +- r 0 y1 | noline M l y1 L x4 y1 \
        x4 b l b Z/noline darkenLess M x4 y1 L r t r y4 x4 b Z/noline lightenLess M l y1 L y1 t r t x4 y1 Z/none M l \
        y1 L y1 t r t r y4 x4 b l b Z M l y1 L x4 y1 r t M x4 y1 L x4 b | l y1 x4 b
        """,
        """
        bevel | adj 12500 | a pin 0 adj 50000; x1 */ ss a 100000; x2 +- r 0 x1; y2 +- b 0 x1 | noline M x1 x1 L x2 x1 \
        x2 y2 x1 y2 Z/noline lightenLess M l t L r t x2 x1 x1 x1 Z/noline darkenLess M l b L x1 y2 x2 y2 r b Z/noline \
        lighten M l t L x1 x1 x1 y2 l b Z/noline darken M r t L r b x2 y2 x2 x1 Z/none M l t L r t r b l b Z M x1 x1 \
        L x2 x1 x2 y2 x1 y2 Z M l t L x1 x1 M l b L x1 y2 M r t L x2 x1 M r b L x2 y2 | x1 x1 x2 y2
        """,
        """
        frame | adj1 12500 | a1 pin 0 adj1 50000; x1 */ ss a1 100000; x4 +- r 0 x1; y4 +- b 0 x1 | M l t L r t r b l \
        b Z M x1 x1 L x1 y4 x4 y4 x4 x1 Z | x1 x1 x4 y4
        """,
        """
        corner | adj1 50000 adj2 50000 | maxAdj1 */ 100000 h ss; maxAdj2 */ 100000 w ss; a1 pin 0 adj1 maxAdj1; a2 \
        pin 0 adj2 maxAdj2; x1 */ ss a2 100000; dy1 */ ss a1 100000; y1 +- b 0 dy1; d +- w 0 h; it ?: d y1 t; ir ?: d \
        r x1 | M l t L x1 t x1 y1 r y1 r b l b Z | l it ir b
        """,
        """
        foldedCorner | adj 16667 | a pin 0 adj 50000; dy2 */ ss a 100000; dy1 */ dy2 1 5; x1 +- r 0 dy2; x2 +- x1 dy1 \
        0; y2 +- b 0 dy2; y1 +- y2 dy1 0 | noline M l t L r t r y2 x1 b l b Z/noline darkenLess M x1 b L x2 y1 r y2 \
        Z/none M x1 b L x2 y1 r y2 x1 b l b l t r t r y2 | l t r y2
        """,
        """
        blockArc | adj1 10800000 adj2 0 adj3 25000 | stAng pin 0 adj1 21599999; enAng pin 0 adj2 21599999; sw1 +- \
        enAng 0 stAng; sw2 +- sw1 21600000 0; swAng ?: sw1 sw1 sw2; wt1 sin wd2 stAng; ht1 cos hd2 stAng; dx1 cat2 \
        wd2 ht1 wt1; dy1 sat2 hd2 ht1 wt1; x1 +- hc dx1 0; y1 +- vc dy1 0; a3 pin 0 adj3 50000; isw +- 0 0 swAng; dr \
        */ ss a3 100000; iwd2 +- wd2 0 dr; ihd2 +- hd2 0 dr; wt2 sin iwd2 enAng; ht2 cos ihd2 enAng; dx2 cat2 iwd2 \
        ht2 wt2; dy2 sat2 ihd2 ht2 wt2; x2 +- hc dx2 0; y2 +- vc dy2 0 | M x1 y1 A wd2 hd2 stAng swAng L x2 y2 A iwd2 \
        ihd2 enAng isw Z | l t r b
        """,
        """
        arc | adj1 16200000 adj2 0 | stAng pin 0 adj1 21599999; enAng pin 0 adj2 21599999; sw1 +- enAng 0 stAng; sw2 \
        +- sw1 21600000 0; swAng ?: sw1 sw1 sw2; wt1 sin wd2 stAng; ht1 cos hd2 stAng; dx1 cat2 wd2 ht1 wt1; dy1 sat2 \
        hd2 ht1 wt1; x1 +- hc dx1 0; y1 +- vc dy1 0 | noline M x1 y1 A wd2 hd2 stAng swAng L hc vc Z/none M x1 y1 A \
        wd2 hd2 stAng swAng | l t r b
        """,
        """
        pie | adj1 0 adj2 16200000 | stAng pin 0 adj1 21599999; enAng pin 0 adj2 21599999; sw1 +- enAng 0 stAng; sw2 \
        +- sw1 21600000 0; swAng ?: sw1 sw1 sw2; wt1 sin wd2 stAng; ht1 cos hd2 stAng; dx1 cat2 wd2 ht1 wt1; dy1 sat2 \
        hd2 ht1 wt1; x1 +- hc dx1 0; y1 +- vc dy1 0; idx cos wd2 2700000; idy sin hd2 2700000; il +- hc 0 idx; ir +- \
        hc idx 0; it +- vc 0 idy; ib +- vc idy 0 | M x1 y1 A wd2 hd2 stAng swAng L hc vc Z | il it ir ib
        """,
        """
        chord | adj1 2700000 adj2 16200000 | stAng pin 0 adj1 21599999; enAng pin 0 adj2 21599999; sw1 +- enAng 0 \
        stAng; sw2 +- sw1 21600000 0; swAng ?: sw1 sw1 sw2; wt1 sin wd2 stAng; ht1 cos hd2 stAng; dx1 cat2 wd2 ht1 \
        wt1; dy1 sat2 hd2 ht1 wt1; x1 +- hc dx1 0; y1 +- vc dy1 0; idx cos wd2 2700000; idy sin hd2 2700000; il +- hc \
        0 idx; ir +- hc idx 0; it +- vc 0 idy; ib +- vc idy 0 | M x1 y1 A wd2 hd2 stAng swAng Z | il it ir ib
        """,
        """
        teardrop | adj 100000 | a pin 0 adj 200000; r2 sqrt 2; tw */ wd2 r2 1; th */ hd2 r2 1; sw */ tw a 100000; sh \
        */ th a 100000; dx1 cos sw 2700000; dy1 sin sh 2700000; x1 +- hc dx1 0; y1 +- vc 0 dy1; x2 +/ hc x1 2; y2 +/ \
        vc y1 2; idx cos wd2 2700000; idy sin hd2 2700000; il +- hc 0 idx; ir +- hc idx 0; it +- vc 0 idy; ib +- vc \
        idy 0 | M l vc A wd2 hd2 cd2 cd4 Q x2 t x1 y1 Q r y2 r vc A wd2 hd2 0 cd4 A wd2 hd2 cd4 cd4 Z | il it ir ib
        """,
        """
        smileyFace | adj 4653 | a pin -4653 adj 4653; x1 */ w 4969 21699; x2 */ w 6215 21600; x3 */ w 13135 21600; x4 \
        */ w 16640 21600; y1 */ h 7570 21600; y3 */ h 16515 21600; dy2 */ h a 100000; y2 +- y3 0 dy2; y4 +- y3 dy2 0; \
        dy3 */ h a 50000; y5 +- y4 dy3 0; wR */ w 1125 21600; hR */ h 1125 21600; idx cos wd2 2700000; idy sin hd2 \
        2700000; il +- hc 0 idx; ir +- hc idx 0; it +- vc 0 idy; ib +- vc idy 0 | M l vc A wd2 hd2 cd2 cd4 A wd2 hd2 \
        3cd4 cd4 A wd2 hd2 0 cd4 A wd2 hd2 cd4 cd4 Z/darkenLess M x2 y1 A wR hR cd2 21600000 Z M x3 y1 A wR hR cd2 \
        21600000 Z/none M x1 y2 Q hc y5 x4 y2 | il it ir ib
        """,
        """
        leftBracket | adj 8333 | maxAdj */ 50000 h ss; a pin 0 adj maxAdj; y1 */ ss a 100000; y2 +- b 0 y1; dx1 cos w \
        2700000; dy1 sin y1 2700000; il +- r 0 dx1; it +- y1 0 dy1; ib +- b 0 it | noline M r b A w y1 cd4 cd4 L l y1 \
        A w y1 cd2 cd4 Z/none M r b A w y1 cd4 cd4 L l y1 A w y1 cd2 cd4 | il it r ib
        """,
        """
        rightBracket | adj 8333 | maxAdj */ 50000 h ss; a pin 0 adj maxAdj; y1 */ ss a 100000; y2 +- b 0 y1; ir cos w \
        2700000; dy1 sin y1 2700000; it +- y1 0 dy1; ib +- b 0 it | noline M l t A w y1 3cd4 cd4 L r y2 A w y1 0 cd4 \
        Z/none M l t A w y1 3cd4 cd4 L r y2 A w y1 0 cd4 | l it ir ib
        """,
        """
        leftBrace | adj1 8333 adj2 50000 | a2 pin 0 adj2 100000; q1 +- 100000 0 a2; q2 min q1 a2; q3 */ q2 1 2; \
        maxAdj1 */ q3 h ss; a1 pin 0 adj1 maxAdj1; y1 */ ss a1 100000; y3 */ h a2 100000; y4 +- y3 y1 0; dx1 cos wd2 \
        2700000; dy1 sin y1 2700000; il +- r 0 dx1; it +- y1 0 dy1; ib +- b 0 it | noline M r b A wd2 y1 cd4 cd4 L hc \
        y4 A wd2 y1 0 -5400000 A wd2 y1 cd4 -5400000 L hc y1 A wd2 y1 cd2 cd4 Z/none M r b A wd2 y1 cd4 cd4 L hc y4 A \
        wd2 y1 0 -5400000 A wd2 y1 cd4 -5400000 L hc y1 A wd2 y1 cd2 cd4 | il it r ib
        """,
        """
        rightBrace | adj1 8333 adj2 50000 | a2 pin 0 adj2 100000; q1 +- 100000 0 a2; q2 min q1 a2; q3 */ q2 1 2; \
        maxAdj1 */ q3 h ss; a1 pin 0 adj1 maxAdj1; y1 */ ss a1 100000; y3 */ h a2 100000; y2 +- y3 0 y1; y4 +- b 0 \
        y1; ir cos wd2 2700000; dy1 sin y1 2700000; it +- y1 0 dy1; ib +- b 0 it | noline M l t A wd2 y1 3cd4 cd4 L \
        hc y2 A wd2 y1 cd2 -5400000 A wd2 y1 3cd4 -5400000 L hc y4 A wd2 y1 0 cd4 Z/none M l t A wd2 y1 3cd4 cd4 L hc \
        y2 A wd2 y1 cd2 -5400000 A wd2 y1 3cd4 -5400000 L hc y4 A wd2 y1 0 cd4 | l it ir ib
        """,
        """
        bracketPair | adj 16667 | a pin 0 adj 50000; x1 */ ss a 100000; x2 +- r 0 x1; y2 +- b 0 x1; il */ x1 29289 \
        100000; ir +- r 0 il; ib +- b 0 il | noline M l x1 A x1 x1 cd2 cd4 L x2 t A x1 x1 3cd4 cd4 L r y2 A x1 x1 0 \
        cd4 L x1 b A x1 x1 cd4 cd4 Z/none M x1 b A x1 x1 cd4 cd4 L l x1 A x1 x1 cd2 cd4 M x2 t A x1 x1 3cd4 cd4 L r \
        y2 A x1 x1 0 cd4 | il il ir ib
        """,
        """
        bracePair | adj 8333 | a pin 0 adj 25000; x1 */ ss a 100000; x2 */ ss a 50000; x3 +- r 0 x2; x4 +- r 0 x1; y2 \
        +- vc 0 x1; y3 +- vc x1 0; y4 +- b 0 x1; it */ x1 29289 100000; il +- x1 it 0; ir +- r 0 il; ib +- b 0 it | \
        none M x2 b A x1 x1 cd4 cd4 L x1 y3 A x1 x1 0 -5400000 A x1 x1 cd4 -5400000 L x1 x1 A x1 x1 cd2 cd4 M x3 t A \
        x1 x1 3cd4 cd4 L x4 y2 A x1 x1 cd2 -5400000 A x1 x1 3cd4 -5400000 L x4 y4 A x1 x1 0 cd4 | il il ir ib
        """,
        """
        round1Rect | adj 16667 | a pin 0 adj 50000; dx1 */ ss a 100000; x1 +- r 0 dx1; idx */ dx1 29289 100000; ir +- \
        r 0 idx | M l t L x1 t A dx1 dx1 3cd4 cd4 L r b l b Z | l t ir b
        """,
        """
        round2SameRect | adj1 16667 adj2 0 | a1 pin 0 adj1 50000; a2 pin 0 adj2 50000; tx1 */ ss a1 100000; tx2 +- r \
        0 tx1; bx1 */ ss a2 100000; bx2 +- r 0 bx1; by1 +- b 0 bx1; ty1 +- b 0 tx1; il */ tx1 29289 100000; ir +- r 0 \
        il | M tx1 t L tx2 t A tx1 tx1 3cd4 cd4 L r by1 A bx1 bx1 0 cd4 L bx1 b A bx1 bx1 cd4 cd4 L l tx1 A tx1 tx1 \
        cd2 cd4 Z | il il ir b
        """,
        """
        round2DiagRect | adj1 16667 adj2 0 | a1 pin 0 adj1 50000; a2 pin 0 adj2 50000; tx1 */ ss a1 100000; tx2 +- r \
        0 tx1; bx1 */ ss a2 100000; bx2 +- r 0 bx1; by1 +- b 0 bx1; ty1 +- b 0 tx1; il */ tx1 29289 100000; ir +- r 0 \
        il; ib +- b 0 il | M tx1 t L bx2 t A bx1 bx1 3cd4 cd4 L r ty1 A tx1 tx1 0 cd4 L bx1 b A bx1 bx1 cd4 cd4 L l \
        tx1 A tx1 tx1 cd2 cd4 Z | il il ir ib
        """,
        """
        snip1Rect | adj 16667 | a pin 0 adj 50000; dx1 */ ss a 100000; x1 +- r 0 dx1; it */ dx1 1 2; ir +/ x1 r 2 | M \
        l t L x1 t r dx1 r b l b Z | l it ir b
        """,
        """
        snip2SameRect | adj1 16667 adj2 0 | a1 pin 0 adj1 50000; a2 pin 0 adj2 50000; tx1 */ ss a1 100000; tx2 +- r 0 \
        tx1; bx1 */ ss a2 100000; bx2 +- r 0 bx1; by1 +- b 0 bx1; ty1 +- b 0 tx1; il */ tx1 1 2; ir +- r 0 il | M tx1 \
        t L tx2 t r tx1 r by1 bx2 b bx1 b l by1 l tx1 Z | il il ir b
        """,
        """
        snip2DiagRect | adj1 0 adj2 16667 | a1 pin 0 adj1 50000; a2 pin 0 adj2 50000; tx1 */ ss a1 100000; tx2 +- r 0 \
        tx1; bx1 */ ss a2 100000; bx2 +- r 0 bx1; by1 +- b 0 bx1; ty1 +- b 0 tx1; il */ bx1 1 2; ir +- r 0 il; ib +- \
        b 0 il | M tx1 t L bx2 t r bx1 r ty1 tx2 b bx1 b l by1 l tx1 Z | il il ir ib
        """,
        """
        snipRoundRect | adj1 16667 adj2 16667 | a1 pin 0 adj1 50000; a2 pin 0 adj2 50000; tx1 */ ss a1 100000; tx2 +- \
        r 0 tx1; bx1 */ ss a2 100000; bx2 +- r 0 bx1; by1 +- b 0 bx1; ty1 +- b 0 tx1; il */ tx1 29289 100000; ir +/ \
        bx2 r 2 | M tx1 t L bx2 t r bx1 r b l b l tx1 A tx1 tx1 cd2 cd4 Z | il il ir b
        """,
        """
        flowChartTerminator |  | x1 */ w 3475 21600; x2 */ w 18125 21600; il */ w 1018 21600; ir */ w 20582 21600; it \
        */ h 3163 21600; ib */ h 18437 21600 | M x1 t L x2 t A x1 vc 3cd4 cd2 L x1 b A x1 vc cd4 cd2 Z | il it ir ib
        """,
        """
        flowChartDocument |  | y1 */ h 17322 21600; y2 */ h 20172 21600; y3 */ h 23922 21600 | M l t L r t r y1 C hc \
        y1 hc y3 l y2 Z | l t r y1
        """,
        """
        flowChartInputOutput |  | x1 */ w 1 5; x2 */ w 4 5 | M l b L x1 t r t x2 b Z | x1 t x2 b
        """,
        """
        flowChartPredefinedProcess |  | x1 */ w 1 8; x2 */ w 7 8 | M l t L r t r b l b Z/none M x1 t L x1 b M x2 t L \
        x2 b | x1 t x2 b
        """,
        """
        flowChartManualOperation |  | x1 */ w 1 5; x2 */ w 4 5 | M l t L r t x2 b x1 b Z | x1 t x2 b
        """,
        """
        flowChartManualInput |  | y1 */ h 1 5 | M l y1 L r t r b l b Z | l y1 r b
        """,
        """
        flowChartMerge |  | x1 */ w 1 4; x2 */ w 3 4 | M l t L r t hc b Z | x1 t x2 vc
        """,
        """
        flowChartOffpageConnector |  | y1 */ h 4 5 | M l t L r t r y1 hc b l y1 Z | l t r y1
        """,
        """
        flowChartDelay |  | idx cos wd2 2700000; idy sin hd2 2700000; il +- hc 0 idx; ir +- hc idx 0; it +- vc 0 idy; \
        ib +- vc idy 0 | M l t L hc t A wd2 hd2 3cd4 cd2 L l b Z | l it ir ib
        """,
        """
        mathPlus | adj1 23520 | a1 pin 0 adj1 73490; dx1 */ w 73490 200000; dy1 */ h 73490 200000; dx2 */ ss a1 \
        200000; x1 +- hc 0 dx1; x2 +- hc 0 dx2; x3 +- hc dx2 0; x4 +- hc dx1 0; y1 +- vc 0 dy1; y2 +- vc 0 dx2; y3 +- \
        vc dx2 0; y4 +- vc dy1 0 | M x1 y2 L x2 y2 x2 y1 x3 y1 x3 y2 x4 y2 x4 y3 x3 y3 x3 y4 x2 y4 x2 y3 x1 y3 Z | x1 \
        y2 x4 y3
        """,
        """
        mathMinus | adj1 23520 | a1 pin 0 adj1 100000; dy1 */ h a1 200000; dx1 */ w 73490 200000; y1 +- vc 0 dy1; y2 \
        +- vc dy1 0; x1 +- hc 0 dx1; x2 +- hc dx1 0 | M x1 y1 L x2 y1 x2 y2 x1 y2 Z | x1 y1 x2 y2
        """,
        """
        mathEqual | adj1 23520 adj2 11760 | a1 pin 0 adj1 36745; a3 */ a1 2 1; most +- 100000 0 a3; a2 pin 0 adj2 \
        most; dy1 */ h a1 100000; dy2 */ h a2 200000; y2 +- vc 0 dy2; y3 +- vc dy2 0; y1 +- y2 0 dy1; y4 +- y3 dy1 0; \
        dx1 */ w 73490 200000; x1 +- hc 0 dx1; x2 +- hc dx1 0 | M x1 y1 L x2 y1 x2 y2 x1 y2 Z M x1 y3 L x2 y3 x2 y4 \
        x1 y4 Z | x1 y1 x2 y4
        """,
    ]
}
