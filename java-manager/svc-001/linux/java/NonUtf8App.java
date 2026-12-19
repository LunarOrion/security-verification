import java.io.*;

public class NonUtf8App {
    public static void main(String[] args) throws Exception {
        System.out.println("line1");
        System.out.println("line2-ok");
        System.out.write(new byte[]{(byte) 0xFF, (byte) 0xFE, (byte) '\n'});
        System.out.flush();
        System.out.println("line3-after-invalid");
    }
}
