from struct import unpack
import socket

def start_fuse_server(path: str) -> socket.socket:
    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(path)
    server.listen(1)
    return server

def wait_for_fuse_client(server, timeout: int = None) -> socket.socket:
    server.settimeout(timeout)
    connection, _ = server.accept()
    return connection

def get_fuse_in_header(connection, timeout: int = None) -> bytes:
    connection.settimeout(timeout)
    data = connection.recv(40)  # 40 is sizeof(struct fuse_in_header)
    return data

def get_fuse_message(connection, timeout: int = None) -> (bytes, bytes):
    header = get_fuse_in_header(connection, timeout)
    length = unpack('<I', header[0:4])
    data = connection.recv(length[0])
    return header, data

def send_data(connection, data: bytes, timeout: int = None) -> None:
    connection.settimeout(timeout)
    connection.sendall(data)

def close_fuse_client_socket(connection) -> None:
    connection.shutdown(socket.SHUT_RDWR)
    connection.close()
