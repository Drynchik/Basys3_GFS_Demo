`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: Gupsu
// 
// Create Date: 07.11.2026 11:51:29
// Design Name: Генератор случайных чисел 
// Module Name: main_set
// Project Name: GFS DEMO
// Description: 
//   - 16 светодиодов: бегущий огонь (sw==0) или ГСЧ на XOR-обратной связи
//   - 7-сегментный индикатор: отображает ВСЁ состояние сдвигового регистра
//     (4 тетрады), но обновляется раз в 4 такта сдвига,
//     поэтому значения "двигаются" вместе с огнями
//   - при sw==0 на индикаторе "OPEN"
//////////////////////////////////////////////////////////////////////////////////
module main_set(
    input  wire        clock_in,   // 100 МГц
    input  wire        rst_n,      // Центральная кнопка сброса (активный 1)
    input  wire        btnU,       // Верхняя кнопка (25 Гц)
    input  wire        btnD,       // Нижняя кнопка (0.25 Гц)
    input  wire [15:0] sw,         // 16 тумблеров
    output reg  [15:0] led,        // 16 светодиодов
    output reg  [6:0]  seg,        // Катоды сегментов (активный 0)
    output reg  [3:0]  an          // Аноды разрядов (активный 0)
    );

    // ==========================================
    // 1. Делитель частоты с выбором скорости
    // ==========================================
    // Разрядность увеличена до 29 бит (чтобы вместить 399_999_999 для 0.25 Гц)
    reg [28:0] clk_div = 29'd0;
    reg [28:0] div_limit;

    wire is_stopped = btnU & btnD;

    always @(*) begin
        case ({btnU, btnD})
            2'b10:   div_limit = 29'd3_999_999;    // Верхняя: 25 Гц (0.04 с)
            2'b01:   div_limit = 29'd399_999_999;  // Нижняя: 0.25 Гц (4 с)
            default: div_limit = 29'd39_999_999;   // Не нажаты: 2.5 Гц (0.4 с)
        endcase
    end

    // Используем >=, чтобы при резком переключении с медленного режима
    // на быстрый счётчик не "перепрыгнул" новый порог
    wire shift_enable = (!is_stopped) && (clk_div >= div_limit);

    always @(posedge clock_in) begin
        if (rst_n)
            clk_div <= 29'd0;
        else if (is_stopped)
            clk_div <= clk_div; // Пауза: удерживаем текущее значение
        else if (shift_enable)
            clk_div <= 29'd0;
        else
            clk_div <= clk_div + 1'b1;
    end

    // ==========================================
    // 2. Логика светодиодов (сдвиговый регистр)
    // ==========================================
    wire [15:0] masked_taps  = led & sw;
    wire        feedback_bit = ^masked_taps;

    // Счётчик тактов сдвига с момента сброса
    reg [15:0] step_cnt = 16'd0;

    always @(posedge clock_in) begin
        if (rst_n) begin
            led      <= 16'b0000_0000_0000_0001;
            step_cnt <= 16'd0;
        end else if (shift_enable) begin
            // Сам сдвиговый регистр
            if (sw == 16'h0000)
                led <= {led[14:0], led[15]};      // бегущий огонь
            else
                led <= {led[14:0], feedback_bit}; // ГСЧ

            // Считаем каждый такт сдвига
            step_cnt <= step_cnt + 1'b1;
        end
    end

    // ==========================================
    // 3. Логика 7-сегментного индикатора
    // ==========================================
    reg [16:0] refresh_cnt = 0;
    always @(posedge clock_in)
        refresh_cnt <= refresh_cnt + 1'b1;

    wire [1:0] active_digit = refresh_cnt[16:15];

    reg [3:0] hex_data;

    always @(*) begin
        an       = 4'b1111;   // по умолчанию выключены
        seg      = 7'b1111111; // по умолчанию выключены (активный 0)
        hex_data = 4'h0;

        if (sw == 16'h0000) begin
            // === РЕЖИМ "ВСЕ ТУМБЛЕРЫ В 0" - ПОКАЗЫВАЕМ "OPEN" ===
            case (active_digit)
                2'b00: begin an = 4'b0111; seg = 7'b1000000; end // 'O'
                2'b01: begin an = 4'b1011; seg = 7'b0001100; end // 'P'
                2'b10: begin an = 4'b1101; seg = 7'b0000110; end // 'E'
                2'b11: begin an = 4'b1110; seg = 7'b1001000; end // 'N'
            endcase
        end else begin
            // === РЕЖИМ ОТОБРАЖЕНИЯ СЧЁТЧИКА ТАКТОВ ===
            case (active_digit)
                2'b00: begin an = 4'b1110; hex_data = step_cnt[3:0];   end // правый
                2'b01: begin an = 4'b1101; hex_data = step_cnt[7:4];   end
                2'b10: begin an = 4'b1011; hex_data = step_cnt[11:8];  end
                2'b11: begin an = 4'b0111; hex_data = step_cnt[15:12]; end // левый
            endcase

            // Декодер HEX
            case (hex_data)
                4'h0: seg = 7'b1000000;
                4'h1: seg = 7'b1111001;
                4'h2: seg = 7'b0100100;
                4'h3: seg = 7'b0110000;
                4'h4: seg = 7'b0011001;
                4'h5: seg = 7'b0010010;
                4'h6: seg = 7'b0000010;
                4'h7: seg = 7'b1111000;
                4'h8: seg = 7'b0000000;
                4'h9: seg = 7'b0010000;
                4'hA: seg = 7'b0001000;
                4'hB: seg = 7'b0000011;
                4'hC: seg = 7'b1000110;
                4'hD: seg = 7'b0100001;
                4'hE: seg = 7'b0000110;
                4'hF: seg = 7'b0001110;
                default: seg = 7'b1111111;
            endcase
        end
    end

endmodule