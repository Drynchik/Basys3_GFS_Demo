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
//   - 7-сегментный индикатор: сквозной счётчик тактов с момента сброса (HEX)
//   - при sw==0 на индикаторе "OPEN"
//   - btnU / btnD: изменение скорости r_speed (+1 / -1 без переполнения: 0.1, 1, 10, 100 Гц)
//   - btnU + btnD одновременно: ручная пауза
//   - btnL: захват эталона в saved_reg и сброс счётчика для измерения периодо
//   - btnR: продолжение хода без стирания saved_reg
// Revision 1.0 - ??????????????? (Gypsu)
// Revision 1.1 - ????????????????? saved_reg?
//                ???? start_stop ??????? r_speed?? AI ?????
//////////////////////////////////////////////////////////////////////////////////
module main_set(
    input  wire        clock_in,   // 100 МГц
    input  wire        rst_n,      // Центральная кнопка сброса (активный 1)
    input  wire        btnU,       // Верхняя кнопка (скорость +1)
    input  wire        btnD,       // Нижняя кнопка (скорость -1)
    input  wire        btnL,       // Левая кнопка (захват эталона)
    input  wire        btnR,       // Правая кнопка (пуск / продолжить)
    input  wire [15:0] sw,         // 16 тумблеров
    output reg  [15:0] led,        // 16 светодиодов (рабочий регистр)
    output reg  [6:0]  seg,        // Катоды сегментов (активный 0)
    output reg  [3:0]  an          // Аноды разрядов (активный 0)
    );

    // ==========================================
    // 1. Антидребезг и регистр скорости r_speed
    // ==========================================
    reg [3:0] r_speed = 4'd1; // Начальная скорость: 1 (1 Гц)

    // Опрос кнопок раз в ~10 мс (1_000_000 тактов при 100 МГц) для защиты от дребезга
    reg [19:0] deb_cnt = 20'd0;
    wire       deb_tick = (deb_cnt == 20'd999_999);

    always @(posedge clock_in) begin
        if (rst_n || deb_tick)
            deb_cnt <= 20'd0;
        else
            deb_cnt <= deb_cnt + 1'b1;
    end

    reg btnU_clean = 1'b0, btnU_prev = 1'b0;
    reg btnD_clean = 1'b0, btnD_prev = 1'b0;

    always @(posedge clock_in) begin
        if (rst_n) begin
            btnU_clean <= 1'b0;
            btnD_clean <= 1'b0;
        end else if (deb_tick) begin
            btnU_clean <= btnU;
            btnD_clean <= btnD;
        end
    end

    // Детектор одиночного нажатия (нарастающий фронт)
    wire btnU_rise = btnU_clean && !btnU_prev;
    wire btnD_rise = btnD_clean && !btnD_prev;

    always @(posedge clock_in) begin
        if (rst_n) begin
            r_speed   <= 4'd1;
            btnU_prev <= 1'b0;
            btnD_prev <= 1'b0;
        end else begin
            btnU_prev <= btnU_clean;
            btnD_prev <= btnD_clean;

            // Меняем скорость только если не зажаты обе кнопки сразу
            if (!(btnU_clean && btnD_clean)) begin
                if (btnU_rise && (r_speed < 4'd3))
                    r_speed <= r_speed + 4'd1;
                else if (btnD_rise && (r_speed > 4'd0))
                    r_speed <= r_speed - 4'd1;
            end
        end
    end

    // ==========================================
    // 2. Делитель частоты с выбором скорости
    // ==========================================
    // 30 бит нужно, чтобы вместить 999_999_999 для 0.1 Гц
    reg [29:0] clk_div = 30'd0;
    reg [29:0] div_limit;

    reg [15:0] saved_reg  = 16'h0000;
    reg        start_stop = 1'b1;      // 1 - сдвиг разрешён, 0 - стоп

    // Ручная пауза (обе кнопки U+D) или остановка по регистру start_stop
    wire is_stopped = (btnU_clean && btnD_clean) || (!start_stop);

    always @(*) begin
        case (r_speed)
            4'd0:    div_limit = 30'd99_999_999;  // 1 Гц (1 с)
            4'd1:    div_limit = 30'd9_999_999;   // 10 Гц (0.1 с) - скорость при старте
            4'd2:    div_limit = 30'd999_999;     // 100 Гц (0.01 с)
            4'd3:    div_limit = 30'd99_999;      // 1000 Гц (0.001 с / 1 мс)
            default: div_limit = 30'd9_999_999;   // 10 Гц по умолчанию
        endcase
    end

    wire shift_enable = (!is_stopped) && (clk_div >= div_limit);

    always @(posedge clock_in) begin
        if (rst_n)
            clk_div <= 30'd0;
        else if (is_stopped)
            clk_div <= clk_div; // Пауза: удерживаем текущее значение
        else if (shift_enable)
            clk_div <= 30'd0;
        else
            clk_div <= clk_div + 1'b1;
    end

    // ==========================================
    // 3. Логика сдвигового регистра, захвата и управления
    // ==========================================
    wire [15:0] masked_taps  = led & sw;
    wire        feedback_bit = ^masked_taps;
    wire [15:0] next_led     = (sw == 16'h0000) ? {led[14:0], led[15]}
                                                : {led[14:0], feedback_bit};

    // Сквозной счётчик тактов сдвига (обнуляется только по rst_n и при захвате)
    reg [15:0] step_cnt = 16'd0;

    always @(posedge clock_in) begin
        if (rst_n) begin
            led        <= 16'b0000_0000_0000_0001;
            saved_reg  <= 16'h0000;
            step_cnt   <= 16'd0;
            start_stop <= 1'b1;
        end else if (btnL) begin
            // Захват текущего состояния и разрешение хода (step_cnt продолжает счёт)
            saved_reg  <= led;
            start_stop <= 1'b0;
            step_cnt = 16'd0;
        end else if (btnR) begin
            // Продолжение хода БЕЗ стирания saved_reg
            start_stop <= 1'b1;
        end else if (shift_enable) begin
            led      <= next_led;
            step_cnt <= step_cnt + 1'b1;

            // Если следующий шаг возвращает нас в сохранённое состояние - стоп
            if (next_led == saved_reg)
                start_stop <= 1'b0;
        end
    end

    // ==========================================
    // 4. Логика 7-сегментного индикатора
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